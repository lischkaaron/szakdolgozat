import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/tour.dart';
import '../services/api_client.dart';
import '../services/tours_service.dart';
import '../widgets/app_widgets.dart';
import '../widgets/map_placeholder.dart';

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
  /// A térkép jobb alsó sarkában lévő gombbal jelennek meg a gyorsgombok.
  bool _quickActionsVisible = false;

  /// Éppen fut-e a "túra befejezése" kérés (közben a gomb letiltva).
  bool _finishing = false;

  BikeTour get _tour => widget.tour;
  ToursService get _toursService => context.read<ToursService>();

  /// A térképen megjelenő jelölők: indulás, az elfogadott résztvevők
  /// (a placeholder útvonal belső pontjain, körbeérve) és az úti cél.
  List<MapPin> get _pins {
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
      // Nincs AppBar: a felső sáv maga a honnan-hová útvonal,
      // az alsó sáv pedig a túra állapotát mutatja.
      body: Stack(
        children: [
          Positioned.fill(
            child: MapPlaceholder(
              showRoute: true,
              pins: _pins,
              caption: 'Élő konvoj – ${_tour.acceptedCount} motoros a térképen',
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: _RouteSummaryCard(tour: _tour),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildQuickActionsButton(),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.bottomCenter,
                    child: _quickActionsVisible
                        ? _buildQuickPanel(context)
                        : const SizedBox(width: double.infinity),
                  ),
                  _buildTourStatusBar(context),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // A térkép jobb alsó sarkában lebegő gomb: ezzel nyílnak ki a gyorsgombok.
  // Nagyobb átmérő (68 px), hogy motoron, kesztyűben is könnyen elérhető legyen.
  Widget _buildQuickActionsButton() {
    return Padding(
      padding: const EdgeInsets.only(right: 16, bottom: 12),
      child: Align(
        alignment: Alignment.centerRight,
        child: Material(
          color: Colors.amber,
          elevation: 4,
          shape: const CircleBorder(),
          child: IconButton(
            tooltip: _quickActionsVisible
                ? 'Gyorsgombok elrejtése'
                : 'Gyorsgombok megnyitása',
            iconSize: 32,
            padding: const EdgeInsets.all(18),
            constraints: const BoxConstraints.tightFor(width: 68, height: 68),
            color: Colors.black,
            onPressed: () {
              setState(() {
                _quickActionsVisible = !_quickActionsVisible;
              });
            },
            icon: Icon(
              _quickActionsVisible ? Icons.close_rounded : Icons.bolt_rounded,
            ),
          ),
        ),
      ),
    );
  }

  // Alsó sáv túra közben: a túra állapota és a vezető. (A hátralévő táv és
  // az érkezési idő a valós útvonal-adatokkal együtt kerül majd ide.)
  Widget _buildTourStatusBar(BuildContext context) {
    final isLeader = _tour.isLeader;
    final leaderName = _tour.leader?.displayName ?? '–';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.25),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.navigation_rounded,
              size: 22,
              color: Colors.black87,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'A túra aktív',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 2),
                Text(
                  'Vezető: $leaderName • ${_tour.acceptedCount} résztvevő',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF616161),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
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
      ),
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
    setState(() {
      _quickActionsVisible = false;
    });
    widget.onEndTour();
  }

  // Gyorsgombok: csak a térkép jobb alsó gombjának megnyomása után jelennek meg.
  Widget _buildQuickPanel(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'GYORSJELZÉSEK A CSAPATNAK',
            textAlign: TextAlign.center,
            style: sectionLabelStyle,
          ),
          const SizedBox(height: 12),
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
              const SizedBox(width: 10),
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
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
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
              const SizedBox(width: 10),
              Expanded(
                child: _QuickButton(
                  label: 'SOS / BAJ VAN',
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
        ],
      ),
    );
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
                  InfoChip(_formatDistance(tour.distanceM!)),
                if (tour.durationS != null)
                  InfoChip(_formatDuration(tour.durationS!)),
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
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        elevation: 4,
      ),
      onPressed: onPressed,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 26),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

/// Távolság olvasható formában (pl. `165 km`, `850 m`).
String _formatDistance(int meters) {
  if (meters < 1000) {
    return '$meters m';
  }

  final km = meters / 1000;
  return '${km.toStringAsFixed(km >= 100 ? 0 : 1)} km';
}

/// Menetidő olvasható formában (pl. `2 ó 45 perc`, `35 perc`).
String _formatDuration(int seconds) {
  final totalMinutes = (seconds / 60).round();
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;

  if (hours == 0) {
    return '$minutes perc';
  }
  if (minutes == 0) {
    return '$hours ó';
  }
  return '$hours ó $minutes perc';
}
