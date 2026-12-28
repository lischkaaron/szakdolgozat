import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../config/map_config.dart';
import 'map_placeholder.dart';

/// Egy jelölő a valódi térképen.
class TourMapMarker {
  const TourMapMarker({
    required this.point,
    required this.label,
    this.type = MapPinType.member,
    this.isSelf = false,
  });

  /// A jelölő koordinátája.
  final LatLng point;

  /// Címke (útvonalpontnál a hely neve, tagnál a monogram).
  final String label;

  /// `start` / `end`: címke-pill; `member`: monogramos kör.
  final MapPinType type;

  /// Igaz a saját (élő GPS) pozícióra: nyílként jelenik meg a térképen.
  final bool isSelf;
}

/// Valódi Mapbox térkép (`flutter_map` + Mapbox stílus-csempék) útvonallal és
/// jelölőkkel.
///
/// Ha nincs beállítva Mapbox token ([MapConfig.isConfigured] hamis), a
/// tartalék (placeholder) térkép jelenik meg, így az alkalmazás és a tesztek
/// token és hálózat nélkül is működnek.
class MapboxMapView extends StatefulWidget {
  const MapboxMapView({
    super.key,
    this.markers = const <TourMapMarker>[],
    this.route = const <LatLng>[],
    this.center,
    this.zoom = MapConfig.defaultZoom,
    this.caption,
    this.borderRadius = BorderRadius.zero,
    this.fitPadding = const EdgeInsets.all(48),
    this.showAttribution = true,
    this.attributionBottom = 6,
    this.followTarget,
    this.followZoom = 15,
    this.rotation,
    this.controller,
    this.autoFit = true,
    this.onUserInteraction,
  });

  /// A térképen megjelenő jelölők.
  final List<TourMapMarker> markers;

  /// Az útvonal pontjai (ha legalább 2 pont van, vonalként megrajzoljuk).
  final List<LatLng> route;

  /// Kezdő középpont. Ha null, az első jelölőre, végső esetben az ország
  /// közepére ülünk rá.
  final LatLng? center;

  /// Kezdő nagyítás.
  final double zoom;

  /// A térkép bal alsó sarkában megjelenő felirat (pl. állapotjelző).
  final String? caption;

  final BorderRadius borderRadius;

  /// Margó, amivel a térkép a jelölők köré igazít (a lebegő kártyák miatt).
  final EdgeInsets fitPadding;

  /// Megjelenjen-e a „© Mapbox © OpenStreetMap” hivatkozás.
  final bool showAttribution;

  /// A hivatkozás távolsága a térkép aljától (pl. ha alsó sáv takarja).
  final double attributionBottom;

  /// Ha meg van adva, a kamera erre a pontra követ (élő navigáció).
  final LatLng? followTarget;

  /// A követés nagyítása.
  final double followZoom;

  /// A térkép elforgatása fokban (pl. navigációban a telefon iránya szerint).
  ///
  /// Ha `null`, a térkép a saját (kézi) állásán marad; ha meg van adva, a
  /// kamera erre a szögre fordul.
  final double? rotation;

  /// A kamera programozott vezérlése (pl. „saját helyzet” gomb).
  final MapboxMapViewController? controller;

  /// Igaz: a térkép a tartalomhoz igazítja a kamerát (jelölők, útvonal).
  /// Szabad nézetben (a felhasználó elmozgatta a térképet) hamis.
  final bool autoFit;

  /// A felhasználó kézzel mozgatta/forgatta a térképet (nem a program).
  final VoidCallback? onUserInteraction;

  @override
  State<MapboxMapView> createState() => _MapboxMapViewState();
}

class _MapboxMapViewState extends State<MapboxMapView> {
  final MapController _controller = MapController();
  bool _mapReady = false;

  @override
  void initState() {
    super.initState();
    widget.controller?._attach(this);
  }

  @override
  void dispose() {
    widget.controller?._detach(this);
    super.dispose();
  }

  /// A kamera mozgatása adott pontra és nagyításra (a vezérlőn át hívva).
  void _moveTo(LatLng point, double zoom) {
    if (!_mapReady || !mounted) {
      return;
    }

    _controller.move(point, zoom);
  }

  @override
  void didUpdateWidget(covariant MapboxMapView oldWidget) {
    super.didUpdateWidget(oldWidget);

    // A térkép forgatása (navigációban a telefon iránya szerint).
    // Ha a rotation null (szabad nézet), nem nyúlunk a térkép állásához.
    if (widget.rotation != null && widget.rotation != oldWidget.rotation) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _applyRotation());
    }

    // Élő követésnél (navigáció) a kamera a saját pozíciót követi.
    if (widget.followTarget != null) {
      if (widget.followTarget != oldWidget.followTarget ||
          widget.followZoom != oldWidget.followZoom) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
      }
      return;
    }

    if (_contentChanged(oldWidget)) {
      // A kamera mozgatása csak a képkocka után biztonságos.
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitToContent());
    }
  }

  /// A kamera a saját (élő GPS) pozícióra mozdul, mint egy navigációban.
  void _follow() {
    if (!_mapReady || !mounted) {
      return;
    }

    final LatLng? target = widget.followTarget;

    if (target != null) {
      _controller.move(target, widget.followZoom);
    }
  }

  /// A térkép beforgatása a megadott irányba (fok).
  void _applyRotation() {
    if (!_mapReady || !mounted) {
      return;
    }

    final double? rotation = widget.rotation;

    if (rotation != null) {
      _controller.rotate(rotation);
    }
  }

  /// Változott-e annyit a tartalom, hogy újra kelljen igazítani a kamerát.
  bool _contentChanged(MapboxMapView old) {
    if (old.route.length != widget.route.length) {
      return true;
    }
    if (old.markers.length != widget.markers.length) {
      return true;
    }
    if (old.center != widget.center) {
      return true;
    }

    final LatLng? oldFirst = old.markers.isEmpty
        ? null
        : old.markers.first.point;
    final LatLng? newFirst = widget.markers.isEmpty
        ? null
        : widget.markers.first.point;

    return oldFirst != newFirst;
  }

  List<LatLng> _contentPoints() {
    return <LatLng>[
      ...widget.route,
      for (final TourMapMarker marker in widget.markers) marker.point,
    ];
  }

  void _fitToContent() {
    if (!_mapReady ||
        !mounted ||
        widget.followTarget != null ||
        !widget.autoFit) {
      return;
    }

    final List<LatLng> points = _contentPoints();

    if (points.isEmpty) {
      return;
    }

    if (points.length == 1) {
      _controller.move(points.first, MapConfig.placeZoom);
      return;
    }

    _controller.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: widget.fitPadding,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!MapConfig.isConfigured) {
      return _MissingTokenMap(
        borderRadius: widget.borderRadius,
        caption: widget.caption,
      );
    }

    final List<LatLng> content = _contentPoints();
    final LatLng initialCenter =
        widget.center ??
        (content.isNotEmpty
            ? content.first
            : const LatLng(MapConfig.defaultLat, MapConfig.defaultLng));

    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: Stack(
        children: [
          FlutterMap(
            mapController: _controller,
            options: MapOptions(
              initialCenter: initialCenter,
              initialZoom: widget.zoom,
              initialRotation: widget.rotation ?? 0,
              backgroundColor: const Color(0xFFE8EDF1),
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all,
              ),
              onMapEvent: (MapEvent event) {
                if (_isUserCameraGesture(event.source)) {
                  widget.onUserInteraction?.call();
                }
              },
              onMapReady: () {
                _mapReady = true;

                if (widget.rotation != null) {
                  _applyRotation();
                }

                if (widget.followTarget != null) {
                  _follow();
                } else {
                  _fitToContent();
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: MapConfig.tileUrlTemplate,
                userAgentPackageName: 'com.example.moto_konvoj',
              ),
              if (widget.route.length > 1)
                PolylineLayer(
                  polylines: <Polyline>[
                    Polyline(
                      points: widget.route,
                      strokeWidth: 5,
                      color: const Color(0xFFFFB300),
                      borderStrokeWidth: 2.5,
                      borderColor: Colors.white,
                    ),
                  ],
                ),
              if (widget.markers.isNotEmpty)
                MarkerLayer(
                  markers: <Marker>[
                    for (final TourMapMarker marker in widget.markers)
                      _toMarker(marker),
                  ],
                ),
            ],
          ),
          if (widget.caption != null)
            Positioned(
              left: 12,
              bottom: 12,
              child: _MapCaption(caption: widget.caption!),
            ),
          if (widget.showAttribution)
            Positioned(
              right: 8,
              bottom: widget.attributionBottom,
              child: const _AttributionBadge(),
            ),
        ],
      ),
    );
  }

  Marker _toMarker(TourMapMarker marker) {
    if (marker.isSelf) {
      return Marker(
        point: marker.point,
        width: 56,
        height: 56,
        // A nyíl a képernyőn mindig felfelé (előre) mutat; a térkép forog alatta.
        rotate: true,
        child: const _SelfMarker(),
      );
    }

    if (marker.type == MapPinType.member) {
      return Marker(
        point: marker.point,
        width: 40,
        height: 40,
        rotate: true,
        child: _MemberMarker(label: marker.label),
      );
    }

    return Marker(
      point: marker.point,
      width: 200,
      height: 44,
      alignment: Alignment.topCenter,
      rotate: true,
      child: _LabelMarker(label: marker.label, type: marker.type),
    );
  }
}

/// A térkép bal alsó sarkában lévő állapotfelirat (mint a placeholderben).
class _MapCaption extends StatelessWidget {
  const _MapCaption({required this.caption});

  final String caption;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.map_outlined, size: 14, color: Colors.grey.shade700),
          const SizedBox(width: 6),
          Text(
            caption,
            style: TextStyle(fontSize: 11, color: Colors.grey.shade800),
          ),
        ],
      ),
    );
  }
}

/// „© Mapbox © OpenStreetMap” – a Mapbox használati feltételei miatt kell.
class _AttributionBadge extends StatelessWidget {
  const _AttributionBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '© Mapbox © OpenStreetMap',
        style: TextStyle(fontSize: 9, color: Colors.grey.shade800),
      ),
    );
  }
}

/// Címke-pill a kezdő- és végpontnak (a térkép jelölése fölött).
class _LabelMarker extends StatelessWidget {
  const _LabelMarker({required this.label, required this.type});

  final String label;
  final MapPinType type;

  @override
  Widget build(BuildContext context) {
    final Color dotColor = type == MapPinType.end
        ? const Color(0xFF212121)
        : Colors.amber;

    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF212121),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A saját (élő GPS) pozíció jelölője: körben nyíl, a haladási irányba forgatva
/// (Google Maps stílusú „helyzetjelző”).
class _SelfMarker extends StatelessWidget {
  const _SelfMarker();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Saját helyzet',
      child: Center(
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.amber, width: 2.5),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          // A nyíl mindig „felfelé” (előre) mutat; a térkép forog alatta.
          child: const Icon(
            Icons.navigation_rounded,
            size: 28,
            color: Colors.amber,
          ),
        ),
      ),
    );
  }
}

/// Résztvevő-jelölő: monogramos kör (mint a placeholderben).
class _MemberMarker extends StatelessWidget {
  const _MemberMarker({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: CircleAvatar(
          radius: 13,
          backgroundColor: Colors.amber,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Colors.black,
            ),
          ),
        ),
      ),
    );
  }
}

/// Tartalék térkép, ha nincs Mapbox token beállítva.
class _MissingTokenMap extends StatelessWidget {
  const _MissingTokenMap({required this.borderRadius, this.caption});

  final BorderRadius borderRadius;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: borderRadius,
      child: ColoredBox(
        color: const Color(0xFFE8EDF1),
        child: Stack(
          children: <Widget>[
            const Positioned.fill(child: CustomPaint(painter: _GridPainter())),
            Center(
              child: Container(
                margin: const EdgeInsets.all(24),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.map_outlined,
                      size: 26,
                      color: Colors.grey.shade700,
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Mapbox térkép',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Állítsd be a MAPBOX_ACCESS_TOKEN fordítási\n'
                      'paramétert, és itt a valódi térkép jelenik meg.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.grey.shade700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (caption != null)
              Positioned(
                left: 12,
                bottom: 12,
                child: _MapCaption(caption: caption!),
              ),
          ],
        ),
      ),
    );
  }
}

/// Rács a tartalék térképhez (a korábbi placeholder mintája).
class _GridPainter extends CustomPainter {
  const _GridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.7)
      ..strokeWidth = 1;

    const double step = 34;
    for (double x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) => false;
}

/// Igaz, ha a térkép-eseményt a felhasználó kézi mozdulata okozta
/// (mozgatás, csípés, forgatás, dupla koppintásos nagyítás, görgő).
bool _isUserCameraGesture(MapEventSource source) {
  switch (source) {
    case MapEventSource.dragStart:
    case MapEventSource.onDrag:
    case MapEventSource.dragEnd:
    case MapEventSource.multiFingerGestureStart:
    case MapEventSource.onMultiFinger:
    case MapEventSource.multiFingerEnd:
    case MapEventSource.doubleTap:
    case MapEventSource.doubleTapHold:
    case MapEventSource.flingAnimationController:
    case MapEventSource.doubleTapZoomAnimationController:
    case MapEventSource.scrollWheel:
    case MapEventSource.cursorKeyboardRotation:
    case MapEventSource.keyboard:
      return true;
    default:
      return false;
  }
}

/// A [MapboxMapView] kamerájának programozott vezérlése.
///
/// A térképen kívüli gombok (pl. „saját helyzetre középre állítás”) ezzel
/// kérhetik a kamera mozgatását.
class MapboxMapViewController {
  _MapboxMapViewState? _state;

  void _attach(_MapboxMapViewState state) {
    _state = state;
  }

  void _detach(_MapboxMapViewState state) {
    if (_state == state) {
      _state = null;
    }
  }

  /// A kamera mozgatása adott pontra és nagyításra.
  void moveTo(LatLng point, {double zoom = MapConfig.placeZoom}) {
    _state?._moveTo(point, zoom);
  }
}
