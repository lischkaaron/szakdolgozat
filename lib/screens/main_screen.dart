import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../config/map_config.dart';
import '../models/map_route.dart';
import '../models/member_position.dart';
import '../models/tour.dart';
import '../services/api_client.dart';
import '../services/heading_service.dart';
import '../services/mapbox_service.dart';
import '../services/positions_service.dart';
import '../services/tour_realtime.dart';
import '../services/tours_service.dart';
import '../utils/format.dart';
import '../utils/route_progress.dart';
import '../widgets/app_widgets.dart';
import '../widgets/map_placeholder.dart';
import '../widgets/mapbox_map_view.dart';

// ---------------------------------------------------------------------------
// 1. KÉPERNYŐ: TÚRA KÉPERNYŐ – térkép, gyorsgombok és a honnan-hová útvonal.
//    Túra indítása után az alsó navigációs sáv eltűnik (lásd
//    main_navigation_screen.dart).
// ---------------------------------------------------------------------------
class MapConvoyScreen extends StatefulWidget {
  /// A megnyitott túra (a backendről, résztvevőkkel együtt).
  final BikeTour tour;

  /// A túra befejezése (vezető) vagy a túra nézet elhagyása (résztvevő) után
  /// hívódik.
  final VoidCallback onEndTour;

  const MapConvoyScreen({
    super.key,
    required this.tour,
    required this.onEndTour,
  });

  @override
  State<MapConvoyScreen> createState() => _MapConvoyScreenState();
}

class _MapConvoyScreenState extends State<MapConvoyScreen> {
  /// Éppen fut-e a "túra befejezése" kérés (közben a gomb letiltva).
  bool _finishing = false;

  /// Mapbox útvonal-lekérdezés a túra koordinátái alapján.
  final MapboxService _mapbox = MapboxService();
  MapRoute? _route;

  /// Élő helyzet: a GPS-stream utolsó pozíciója és haladási iránya.
  StreamSubscription<Position>? _positionSub;
  LatLng? _myPosition;
  double _myHeading = 0;

  /// A telefon iránytűje: amerre a készülék néz, arra fordul a térkép.
  final HeadingService _headingService = HeadingService();
  StreamSubscription<double>? _headingSub;
  double? _compassHeading;

  /// A navigációs állapot: hátralévő táv/idő és a következő manőver.
  NavigationProgress? _progress;

  /// Követi-e a kamera a saját pozíciót a telefon irányával (navigációs nézet).
  /// Ha a felhasználó kézzel mozgatja/forgatja a térképet, kikapcsol, és a
  /// jobb alsó gombbal lehet visszaállítani.
  bool _followMode = true;

  /// Valós idejű kapcsolat a túrához (Socket.io) és a tagok legutóbbi pozíciói.
  TourRealtime? _realtime;
  StreamSubscription<MemberPosition>? _positionUpdates;
  final Map<String, MemberPosition> _memberPositions =
      <String, MemberPosition>{};

  /// A saját pozíció küldésének szabályozása (ne menjen minden GPS-fixnél).
  DateTime? _lastSendAt;
  LatLng? _lastSentPoint;

  BikeTour get _tour => widget.tour;
  ToursService get _toursService => context.read<ToursService>();
  PositionsService get _positionsService => context.read<PositionsService>();

  @override
  void initState() {
    super.initState();
    _loadRoute();
    _startPositionTracking();
    _startCompass();
    _startRealtime();
  }

  @override
  void dispose() {
    _positionUpdates?.cancel();
    _realtime?.dispose();
    _headingSub?.cancel();
    _positionSub?.cancel();
    _mapbox.close();
    super.dispose();
  }

  /// A telefon iránytűjének figyelése: amerre a készülék néz, arra fordul a
  /// térkép (a saját pozíció nyila közben mindig előre mutat).
  ///
  /// Csak beállított Mapbox tokennel indul, így a tesztek nem érnek el
  /// platform-csatornát.
  void _startCompass() {
    if (!MapConfig.isConfigured || !_tour.hasCoordinates) {
      return;
    }

    try {
      _headingSub = _headingService.headings.listen(
        _onHeading,
        onError: (Object error) {
          assert(() {
            debugPrint('[nav] iránytű hiba: $error');
            return true;
          }());
        },
      );
    } on Exception {
      // Iránytű nélkül a GPS haladási iránya marad a forgatás alapja.
    }
  }

  void _onHeading(double heading) {
    if (!mounted) {
      return;
    }

    _compassHeading = heading;

    // Szabad nézetben (kézi mozgatás után) nem forgatjuk a térképet.
    if (!_followMode) {
      return;
    }

    // Apró ingadozásnál nem kell újrarajzolni a térképet.
    if ((heading - _myHeading).abs() < 1) {
      return;
    }

    setState(() => _myHeading = heading);
  }

  /// A felhasználó kézzel mozgatta/forgatta a térképet: szabad nézet.
  void _onMapGesture() {
    if (!_followMode) {
      return;
    }

    setState(() => _followMode = false);
  }

  /// Jobb alsó gomb: a kamera visszaáll a saját helyzetre, a telefon
  /// irányába (előre) fordítva – mint a Google Maps „saját helyzet” gombja.
  void _recenterOnMap() {
    setState(() => _followMode = true);

    if (_myPosition == null) {
      _startPositionTracking();
    }
  }

  /// Valós idejű kapcsolat: belépünk a túra szobájába (Socket.io), lekérjük a
  /// legutóbbi pozíciókat, majd figyeljük a frissítéseket (`position:update`).
  ///
  /// Csak beállított Mapbox tokennel indul, így a tesztek nem nyitnak hálózatot.
  Future<void> _startRealtime() async {
    if (!MapConfig.isConfigured || !_tour.hasCoordinates) {
      return;
    }

    final ApiClient client = context.read<ApiClient>();
    final String? token = client.token;

    if (token == null || token.isEmpty) {
      return;
    }

    final TourRealtime realtime = TourRealtime(
      apiBaseUrl: client.baseUrl,
      token: token,
    );

    _positionUpdates = realtime.positions.listen(_onMemberPosition);
    _realtime = realtime;
    realtime.connect(_tour.id);

    try {
      final List<MemberPosition> initial = await _positionsService
          .fetchPositions(_tour.id);

      if (!mounted || initial.isEmpty) {
        return;
      }

      setState(() {
        for (final MemberPosition position in initial) {
          _memberPositions[position.userId] = position;
        }
      });
    } on ApiException {
      // A korábbi pozíciók hiánya nem akadály: a socket frissítései megjönnek.
    }
  }

  void _onMemberPosition(MemberPosition position) {
    if (!mounted || position.userId.isEmpty) {
      return;
    }

    setState(() {
      _memberPositions[position.userId] = position;
    });
  }

  /// A túra útvonalának lekérése a Mapbox Directions API-ból (manőverekkel).
  ///
  /// Csak akkor indul kérés, ha a túrához mentettük a két végpont koordinátáját
  /// és be van állítva a Mapbox token; különben a tartalék térkép jelenik meg.
  Future<void> _loadRoute() async {
    final LatLng? from = _tour.originLatLng;
    final LatLng? to = _tour.destinationLatLng;

    if (from == null || to == null || !MapConfig.isConfigured) {
      return;
    }

    try {
      final MapRoute route = await _mapbox.directions(from, to);

      if (!mounted) {
        return;
      }

      setState(() {
        _route = route;
        _progress = _computeProgress(_myPosition);
      });
    } on ApiException {
      // Az útvonal hiánya nem akadálya a túra lebonyolításának: a jelölők
      // ilyenkor is látszanak, csak a vonal marad el.
    }
  }

  /// Az élő helyzet követése (GPS): a saját pozíció, a nyíl iránya és a
  /// navigációs sáv frissül valós időben.
  ///
  /// Csak beállított Mapbox tokennel indul, így a tesztek nem érnek el
  /// platform-csatornát.
  Future<void> _startPositionTracking() async {
    if (!MapConfig.isConfigured || !_tour.hasCoordinates) {
      return;
    }

    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }

      _positionSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 3,
        ),
      ).listen(_onPosition);
    } on Exception {
      // Ha a helymeghatározás nem érhető el, a térkép statikus marad.
    }
  }

  void _onPosition(Position position) {
    if (!mounted) {
      return;
    }

    final LatLng point = LatLng(position.latitude, position.longitude);

    setState(() {
      _myPosition = point;
      // Ha nincs iránytű, a GPS haladási iránya lesz a térkép forgatásának
      // alapja; a heading -1 lehet, ha a platform nem tudja (pl. álló helyzet).
      if (_compassHeading == null && position.heading >= 0) {
        _myHeading = position.heading;
      }
      _progress = _computeProgress(point);
    });

    unawaited(_publishPosition(position));
  }

  /// A saját pozíció felküldése a backendre, hogy a többi résztvevő térképén
  /// valós időben frissüljön: legfeljebb 5 másodpercenként és 10 méter után.
  Future<void> _publishPosition(Position position) async {
    if (!MapConfig.isConfigured) {
      return;
    }

    final DateTime now = DateTime.now();
    final LatLng point = LatLng(position.latitude, position.longitude);
    final LatLng? lastPoint = _lastSentPoint;
    final DateTime? lastAt = _lastSendAt;

    final bool movedEnough =
        lastPoint == null || distanceMeters(lastPoint, point) >= 10;
    final bool waitedEnough =
        lastAt == null || now.difference(lastAt) >= const Duration(seconds: 5);

    if (!movedEnough || !waitedEnough) {
      return;
    }

    _lastSendAt = now;
    _lastSentPoint = point;

    try {
      await _positionsService.sendPosition(
        _tour.id,
        lat: position.latitude,
        lng: position.longitude,
        speedMps: position.speed >= 0 ? position.speed : null,
        heading: position.heading >= 0 ? position.heading : null,
      );
    } on ApiException {
      // A pozícióküldés hibája nem akadályozza a navigációt.
    }
  }

  /// A navigációs állapot a pozíció és a betöltött útvonal alapján.
  NavigationProgress? _computeProgress(LatLng? position) {
    final MapRoute? route = _route;

    if (route == null || route.points.isEmpty || position == null) {
      return null;
    }

    final projected = projectOnRoute(route.points, position);
    return navigationProgress(route, projected.alongM);
  }

  /// A valódi térkép jelölői: indulás, a résztvevők monogramjai (a
  /// kiindulópont körül, amíg nincs élő helyzetük) és az úti cél.
  List<TourMapMarker> _mapMarkers() {
    final LatLng? origin = _tour.originLatLng;
    final LatLng? destination = _tour.destinationLatLng;
    final List<TourMapMarker> markers = <TourMapMarker>[];

    if (origin != null) {
      markers.add(
        TourMapMarker(
          point: origin,
          label: _tour.originName,
          type: MapPinType.start,
        ),
      );

      final members = _tour.acceptedMembers;
      for (var i = 0; i < members.length; i++) {
        final TourMember member = members[i];

        // A saját pozíciót külön, nyílként rajzoljuk (lent).
        if (member.isSelf && _myPosition != null) {
          continue;
        }

        // Ha érkezett valós pozíció a tagról (REST vagy Socket.io), azt
        // használjuk; különben a kiindulópont körül jelenik meg.
        final MemberPosition? live = _memberPositions[member.userId];

        markers.add(
          TourMapMarker(
            point: live?.point ?? _spreadAround(origin, i, members.length),
            label: member.initials,
          ),
        );
      }
    }

    if (destination != null) {
      markers.add(
        TourMapMarker(
          point: destination,
          label: _tour.destinationName,
          type: MapPinType.end,
        ),
      );
    }

    // A saját (élő GPS) pozíció nyílként, a legfelső rétegben.
    if (_myPosition != null) {
      markers.add(
        TourMapMarker(
          point: _myPosition!,
          label: 'Saját helyzet',
          isSelf: true,
        ),
      );
    }

    return markers;
  }

  /// A tagok jelölőinek enyhe széthúzása a kiindulópont körül, hogy ne fedjék
  /// egymást (az élő helyzet a következő fejlesztési szakaszban kerül ide).
  LatLng _spreadAround(LatLng point, int index, int total) {
    if (total <= 1) {
      return point;
    }

    final double angle = (2 * math.pi * index) / total;
    const double radius = 0.006;

    return LatLng(
      point.latitude + radius * math.cos(angle),
      point.longitude + radius * math.sin(angle),
    );
  }

  /// A térkép: valódi Mapbox térkép, ha a túrához van koordináta; különben a
  /// korábbi placeholder (pl. régebbi, koordináta nélküli túráknál).
  Widget _buildMap() {
    if (!_tour.hasCoordinates) {
      return MapPlaceholder(
        showRoute: true,
        pins: _fallbackPins,
        caption: 'Élő konvoj – ${_tour.acceptedCount} motoros a térképen',
      );
    }

    return MapboxMapView(
      markers: _mapMarkers(),
      route: _route?.points ?? const <LatLng>[],
      // Élő helyzetnél a kamera a saját pozíciót követi, GPS-nagyítással.
      followTarget: _followMode ? _myPosition : null,
      followZoom: 16,
      // A térkép a telefon irányába fordul (a nyíl mindig előre mutat rajta).
      // Szabad nézetben (kézi mozgatás után) nem nyúlunk a kamerához.
      rotation: _followMode && _myPosition != null ? -_myHeading : null,
      autoFit: _followMode,
      onUserInteraction: _onMapGesture,
      // A felső sáv, az alsó blokk és a „saját helyzet” gomb alól maradjon
      // szabadon a térkép.
      fitPadding: const EdgeInsets.fromLTRB(40, 230, 40, 270),
      attributionBottom: 290,
    );
  }

  // Jobb alsó gomb a gyorsgombok fölött: a kamerát középre és a telefon
  // irányába (előre) állítja – visszafókuszál a saját helyzetre.
  Widget _buildRecenterMapButton() {
    return Material(
      color: Colors.white,
      elevation: 4,
      shape: const CircleBorder(),
      child: IconButton(
        key: const Key('tourRecenterButton'),
        tooltip: 'Saját helyzetre',
        iconSize: 26,
        padding: const EdgeInsets.all(12),
        color: _followMode ? Colors.black87 : Colors.amber.shade900,
        onPressed: _recenterOnMap,
        icon: const Icon(Icons.my_location_rounded),
      ),
    );
  }

  /// A tartalék (placeholder) térkép jelölői: indulás, az elfogadott
  /// résztvevők (az útvonal belső pontjain, körbeérve) és az úti cél.
  List<MapPin> get _fallbackPins {
    final points = MapPlaceholder.routePoints;
    final members = _tour.acceptedMembers;
    final pins = <MapPin>[
      MapPin(
        left: points.first.dx,
        top: points.first.dy,
        label: _tour.originName,
        type: MapPinType.start,
      ),
    ];

    for (var i = 0; i < members.length; i++) {
      final point = points[1 + (i % (points.length - 2))];
      pins.add(
        MapPin(left: point.dx, top: point.dy, label: members[i].initials),
      );
    }

    pins.add(
      MapPin(
        left: points.last.dx,
        top: points.last.dy,
        label: _tour.destinationName,
        type: MapPinType.end,
      ),
    );

    return pins;
  }

  void _showNotification(BuildContext context, String message, Color color) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        backgroundColor: color,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Nincs AppBar: felül a navigációs sáv (következő manőver), alul egy
      // Google Maps-szerű blokk (gyorsgombok + érkezési idő).
      body: Stack(
        children: [
          Positioned.fill(child: _buildMap()),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: _buildTopBanner(),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // „Saját helyzetre” gomb a gyorsgombok fölött, jobbra.
                Padding(
                  padding: const EdgeInsets.only(right: 16, bottom: 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _buildRecenterMapButton(),
                  ),
                ),
                _buildBottomPanel(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Felső sáv: navigáció közben a következő manőver, egyébként az útvonal.
  Widget _buildTopBanner() {
    final NavigationProgress? progress = _progress;
    final RouteStep? nextStep = progress?.nextStep;

    if (progress != null && nextStep != null) {
      return _ManeuverBanner(
        step: nextStep,
        distanceM: progress.distanceToManeuverM,
      );
    }

    return _RouteSummaryCard(tour: _tour);
  }

  // Alsó blokk (Google Maps stílus): felül a mindig látható gyorsgombok,
  // alattuk az érkezési idő és a túra adatai – egyetlen blokkban.
  Widget _buildBottomPanel(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 16,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      // A fehér sáv a képernyő aljáig ér (a rendszer navigációs sávjának
      // területét is kitölti), a tartalom a biztonságos részen belül marad.
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _QuickButton(
                      label: 'LASSÍTÁS',
                      icon: Icons.arrow_downward_rounded,
                      color: Colors.orange.shade800,
                      onPressed: () => _showNotification(
                        context,
                        'Jelzés elküldve: Lassítás kérése!',
                        Colors.orange.shade800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _QuickButton(
                      label: 'GYORSÍTÁS',
                      icon: Icons.arrow_upward_rounded,
                      color: Colors.blue.shade700,
                      onPressed: () => _showNotification(
                        context,
                        'Jelzés elküldve: Tempó növelése!',
                        Colors.blue.shade700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _QuickButton(
                      label: 'PIHENŐ',
                      icon: Icons.local_gas_station_rounded,
                      color: Colors.teal.shade700,
                      onPressed: () => _showNotification(
                        context,
                        'Jelzés elküldve: Megállás / Tankolás!',
                        Colors.teal.shade700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _QuickButton(
                      label: 'SOS',
                      icon: Icons.warning_amber_rounded,
                      color: Colors.red.shade800,
                      onPressed: () => _showNotification(
                        context,
                        'VÉSZJELZÉS ELKÜLDVE A CSAPATNAK!',
                        Colors.red.shade900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _buildInfoRow(context),
            ],
          ),
        ),
      ),
    );
  }

  // Az alsó blokk infósora: érkezési idő, hátralévő táv/idő, vezető és az X.
  Widget _buildInfoRow(BuildContext context) {
    final bool isLeader = _tour.isLeader;
    final String leaderName = _tour.leader?.displayName ?? '–';

    final NavigationProgress? progress = _progress;
    final int? remainingDistanceM =
        progress?.remainingDistanceM ?? _tour.distanceM;
    final int? remainingDurationS =
        progress?.remainingDurationS ?? _tour.durationS;

    final String etaLabel = remainingDurationS == null
        ? '–'
        : _formatEta(DateTime.now().add(Duration(seconds: remainingDurationS)));

    final String remainingDetails = [
      if (remainingDistanceM != null) formatDistance(remainingDistanceM),
      if (remainingDurationS != null) formatDuration(remainingDurationS),
    ].join(' • ');

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('ÉRKEZÉS', style: sectionLabelStyle),
              const SizedBox(height: 2),
              Text(
                etaLabel,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  height: 1.15,
                ),
              ),
              if (remainingDetails.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  remainingDetails,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 2),
              Text(
                'Vezető: $leaderName • ${_tour.acceptedCount} résztvevő',
                style: const TextStyle(fontSize: 12, color: Color(0xFF616161)),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        // Google Maps-szerű X gomb: megerősítés után zárja le a túrát
        // (a vezető a backendre is elmenti a befejezést).
        Material(
          color: const Color(0xFFF1F3F4),
          shape: const CircleBorder(),
          child: IconButton(
            tooltip: isLeader ? 'Túra befejezése' : 'Kilépés a túra nézetből',
            onPressed: _finishing ? null : () => _confirmEndTour(context),
            icon: const Icon(Icons.close_rounded, color: Color(0xFF212121)),
          ),
        ),
      ],
    );
  }

  // Megerősítést kér, mielőtt a túra lezárul (vezető) vagy a nézet bezárul
  // (résztvevő).
  Future<void> _confirmEndTour(BuildContext context) async {
    final bool isLeader = _tour.isLeader;
    final bool? shouldEnd = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(isLeader ? 'Túra befejezése' : 'Kilépés a nézetből'),
          content: Text(
            isLeader
                ? 'Biztosan be akarod fejezni a túrát?'
                : 'A túra a vezetőnél tovább fut, a részvételed megmarad. '
                      'Kilépsz a túra nézetéből?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('MÉGSE'),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.red.shade800),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(
                isLeader ? 'TÚRA BEFEJEZÉSE' : 'KILÉPÉS A NÉZETBŐL',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        );
      },
    );

    if (shouldEnd != true || !mounted) {
      return;
    }

    if (isLeader) {
      await _finishTour();
    } else {
      _endTour();
    }
  }

  // A vezető a túra befejezésekor a backendre is elmenti a `finished`
  // státuszt, és csak siker esetén zárja be a túra nézetet.
  Future<void> _finishTour() async {
    if (_finishing) {
      return;
    }

    setState(() => _finishing = true);

    try {
      await _toursService.updateTour(_tour.id, status: 'finished');

      if (!mounted) {
        return;
      }

      _endTour();
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }

      setState(() => _finishing = false);
      _showNotification(context, error.message, Colors.red.shade800);
    }
  }

  // A megerősítés után ténylegesen lezárja a túra nézetet.
  void _endTour() {
    widget.onEndTour();
  }
}

// Felső sáv: honnan, hová megyünk (Google Maps-szerű útvonal-sáv).
class _RouteSummaryCard extends StatelessWidget {
  final BikeTour tour;

  const _RouteSummaryCard({required this.tour});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      elevation: 3,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text('ÚTVONAL', style: sectionLabelStyle),
                const Spacer(),
                IconButton(
                  tooltip: 'Beállítások',
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(),
                  icon: const Icon(
                    Icons.settings_outlined,
                    size: 20,
                    color: Color(0xFF616161),
                  ),
                  onPressed: () {},
                ),
                const SizedBox(width: 6),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                _RoutePoint(color: Colors.amber, label: tour.originName),
                const Icon(
                  Icons.arrow_forward_rounded,
                  size: 16,
                  color: Color(0xFF616161),
                ),
                _RoutePoint(
                  color: const Color(0xFF212121),
                  label: tour.destinationName,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (tour.distanceM != null)
                  InfoChip(formatDistance(tour.distanceM!)),
                if (tour.durationS != null)
                  InfoChip(formatDuration(tour.durationS!)),
                InfoChip('${tour.acceptedCount} motoros'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RoutePoint extends StatelessWidget {
  final Color color;
  final String label;

  const _RoutePoint({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}

class _QuickButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onPressed;

  const _QuickButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        elevation: 2,
      ),
      onPressed: onPressed,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 22),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

// Felső sáv navigáció közben: a következő manőver (Google Maps stílus).
class _ManeuverBanner extends StatelessWidget {
  final RouteStep step;
  final int distanceM;

  const _ManeuverBanner({required this.step, required this.distanceM});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      elevation: 3,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
        child: Row(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: Colors.amber,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                _iconFor(step.direction),
                size: 36,
                color: Colors.black,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    formatDistance(distanceM),
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    step.instruction,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (step.name.isNotEmpty)
                    Text(
                      step.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF616161),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static IconData _iconFor(ManeuverDirection direction) {
    switch (direction) {
      case ManeuverDirection.left:
      case ManeuverDirection.slightLeft:
        return Icons.turn_left_rounded;
      case ManeuverDirection.right:
      case ManeuverDirection.slightRight:
        return Icons.turn_right_rounded;
      case ManeuverDirection.uturn:
        return Icons.u_turn_left_rounded;
      case ManeuverDirection.arrive:
        return Icons.flag_rounded;
      case ManeuverDirection.straight:
      case ManeuverDirection.depart:
      case ManeuverDirection.other:
        return Icons.straight_rounded;
    }
  }
}

/// Érkezési idő óra:perc formában (pl. `14:32`).
String _formatEta(DateTime time) {
  final String hour = time.hour.toString().padLeft(2, '0');
  final String minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}
