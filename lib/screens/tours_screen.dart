import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/tour.dart';
import '../services/api_client.dart';
import '../services/tours_service.dart';
import '../widgets/app_widgets.dart';

// ---------------------------------------------------------------------------
// 3. KÉPERNYŐ: TÚRÁIM – a saját (mentett / indított) túrák és a beérkező
//    meghívások. Minden adat a backendről jön (GET /api/tours).
// ---------------------------------------------------------------------------
class ToursScreen extends StatefulWidget {
  /// Aktív túra megnyitása a túra képernyőn.
  final ValueChanged<BikeTour> onOpenTour;

  const ToursScreen({super.key, required this.onOpenTour});

  @override
  State<ToursScreen> createState() => _ToursScreenState();
}

class _ToursScreenState extends State<ToursScreen> {
  List<BikeTour> _tours = const <BikeTour>[];
  bool _loading = true;
  String? _error;

  /// Az éppen zajló művelet (elfogadás, indítás, törlés) túra-azonosítója,
  /// hogy közben ne induljon párhuzamos kérés.
  String? _busyTourId;

  ToursService get _toursService => context.read<ToursService>();

  @override
  void initState() {
    super.initState();
    // A kezdeti állapot már "töltés" (spinner), ezért itt nem kell újra jelezni.
    _loadTours(showSpinner: false);
  }

  /// A túrák betöltése a backendről. [showSpinner] false esetén (lehúzásos
  /// frissítés) a lista a betöltés alatt is látható marad.
  Future<void> _loadTours({bool showSpinner = true}) async {
    if (showSpinner) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final tours = await _toursService.fetchTours();

      if (!mounted) {
        return;
      }

      setState(() {
        _tours = tours;
        _error = null;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _error = error.message;
        _loading = false;
      });
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  /// Egy művelet futtatása: közben a kártya gombjai letiltva, hiba esetén a
  /// backend üzenete jelenik meg.
  Future<void> _runAction(String tourId, Future<void> Function() action) async {
    if (_busyTourId != null) {
      return;
    }

    setState(() => _busyTourId = tourId);

    try {
      await action();
    } on ApiException catch (error) {
      if (mounted) {
        _showMessage(error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _busyTourId = null);
      }
    }
  }

  /// A lista egy elemének lecserélése a backendről kapott friss példányra.
  void _replaceTour(BikeTour updated) {
    if (!mounted) {
      return;
    }

    setState(() {
      _tours = [
        for (final tour in _tours)
          if (tour.id == updated.id) updated else tour,
      ];
    });
  }

  void _removeTour(String tourId) {
    if (!mounted) {
      return;
    }

    setState(() {
      _tours = _tours.where((tour) => tour.id != tourId).toList();
    });
  }

  Future<void> _respondToInvite(BikeTour tour, {required bool accept}) {
    return _runAction(tour.id, () async {
      final updated = await _toursService.respondToInvite(
        tour.id,
        accept: accept,
      );

      _replaceTour(updated);

      if (!mounted) {
        return;
      }

      _showMessage(
        accept
            ? 'Meghívás elfogadva: ${tour.title}'
            : 'Meghívás elutasítva: ${tour.title}',
      );
    });
  }

  /// Mentett (draft) vagy ütemezett túra elindítása: a backend `active`
  /// státuszra állítja, majd megnyílik a túra képernyő.
  Future<void> _startTour(BikeTour tour) {
    return _runAction(tour.id, () async {
      final updated = await _toursService.updateTour(tour.id, status: 'active');

      _replaceTour(updated);

      if (!mounted) {
        return;
      }

      widget.onOpenTour(updated);
    });
  }

  Future<void> _deleteTour(BikeTour tour) async {
    final confirmed = await _confirm(
      title: 'Túra törlése',
      message:
          'Biztosan törlöd a(z) „${tour.title}” túrát? '
          'A meghívások is törlődnek, ez nem vonható vissza.',
      confirmLabel: 'TÖRLÉS',
    );

    if (confirmed != true) {
      return;
    }

    await _runAction(tour.id, () async {
      await _toursService.deleteTour(tour.id);
      _removeTour(tour.id);

      if (!mounted) {
        return;
      }

      _showMessage('Túra törölve: ${tour.title}');
    });
  }

  Future<void> _leaveTour(BikeTour tour) async {
    final self = tour.selfMember;

    if (self == null) {
      return;
    }

    final confirmed = await _confirm(
      title: 'Kilépés a túrából',
      message: 'Biztosan kilépsz a(z) „${tour.title}” túrából?',
      confirmLabel: 'KILÉPÉS',
    );

    if (confirmed != true) {
      return;
    }

    await _runAction(tour.id, () async {
      await _toursService.removeMember(tour.id, self.userId);
      _removeTour(tour.id);

      if (!mounted) {
        return;
      }

      _showMessage('Kiléptél: ${tour.title}');
    });
  }

  Future<bool?> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('MÉGSE'),
            ),
            TextButton(
              key: const Key('confirmDialogButton'),
              style: TextButton.styleFrom(foregroundColor: Colors.red.shade800),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(
                confirmLabel,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // A meghívottak és a már elutasítottak a felső szekcióba kerülnek,
    // a saját (vezetőként vagy elfogadott résztvevőként látott) túrák alá.
    final invites = _tours
        .where(
          (tour) =>
              tour.myParticipation == 'invited' ||
              tour.myParticipation == 'declined',
        )
        .toList();
    final mine = _tours
        .where((tour) => tour.myParticipation == 'accepted')
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Túráim')),
      body: RefreshIndicator(
        onRefresh: () => _loadTours(showSpinner: false),
        child: _buildBody(invites, mine),
      ),
    );
  }

  Widget _buildBody(List<BikeTour> invites, List<BikeTour> mine) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 72),
          ErrorRetryView(message: _error!, onRetry: () => _loadTours()),
        ],
      );
    }

    if (_tours.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [_EmptyTours()],
      );
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        if (invites.isNotEmpty) ...[
          SectionTitle('Beérkező meghívások (${invites.length})'),
          for (final tour in invites)
            _InviteCard(
              tour: tour,
              busy: _busyTourId == tour.id,
              onAccept: () => _respondToInvite(tour, accept: true),
              // Elutasítás után már csak elfogadni lehet.
              onDecline: tour.myParticipation == 'invited'
                  ? () => _respondToInvite(tour, accept: false)
                  : null,
            ),
          if (mine.isNotEmpty) const SizedBox(height: 12),
        ],
        if (mine.isNotEmpty) ...[
          SectionTitle('Saját túráim (${mine.length})'),
          for (final tour in mine)
            _TourCard(
              tour: tour,
              busy: _busyTourId == tour.id,
              onStart: () => _startTour(tour),
              onOpen: () => widget.onOpenTour(tour),
              onDelete: () => _deleteTour(tour),
              onLeave: () => _leaveTour(tour),
            ),
        ],
      ],
    );
  }
}

// ------------------------------- SEGÉDWIDGETEK ------------------------------

/// A túra státuszához tartozó felirat és színek.
class _StatusStyle {
  final String label;
  final Color background;
  final Color foreground;

  const _StatusStyle(this.label, this.background, this.foreground);
}

_StatusStyle _statusStyle(String status) {
  switch (status) {
    case 'draft':
      return const _StatusStyle(
        'Tervezet',
        Color(0xFFE0E0E0),
        Color(0xFF424242),
      );
    case 'planned':
      return const _StatusStyle(
        'Ütemezve',
        Color(0xFFE3F2FD),
        Color(0xFF1565C0),
      );
    case 'active':
      return const _StatusStyle('Aktív', Color(0xFFE8F5E9), Color(0xFF2E7D32));
    case 'finished':
    default:
      return const _StatusStyle(
        'Befejezett',
        Color(0xFFF1F3F4),
        Color(0xFF616161),
      );
  }
}

String _formatScheduledAt(DateTime value) {
  final local = value.toLocal();
  String two(int number) => number.toString().padLeft(2, '0');

  return '${local.year}. ${two(local.month)}. ${two(local.day)}. '
      '${two(local.hour)}:${two(local.minute)}';
}

ButtonStyle _amberButtonStyle() {
  return ElevatedButton.styleFrom(
    backgroundColor: Colors.amber,
    foregroundColor: Colors.black,
    padding: const EdgeInsets.symmetric(vertical: 12),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    elevation: 2,
  );
}

ButtonStyle _outlinedButtonStyle({
  Color foreground = Colors.black,
  Color border = const Color(0xFFBDBDBD),
}) {
  return OutlinedButton.styleFrom(
    foregroundColor: foreground,
    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
    side: BorderSide(color: border),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  );
}

class _EmptyTours extends StatelessWidget {
  const _EmptyTours();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(24, 72, 24, 24),
      child: Column(
        children: [
          Icon(Icons.route_outlined, size: 48, color: Color(0xFF9E9E9E)),
          SizedBox(height: 12),
          Text(
            'Még nincs túrád',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 6),
          Text(
            'Tervezz egy túrát a Tervezés fülön, és mentsd el – itt fog '
            'megjelenni. A barátaid által küldött meghívások is itt látszanak.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Color(0xFF616161)),
          ),
        ],
      ),
    );
  }
}

/// A kártyák közös fehér háttere (a Közösség fül kártyáihoz hasonló stílus).
class _CardShell extends StatelessWidget {
  final Widget child;

  const _CardShell({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Egy beérkező meghívás kártyája (elfogadás / elutasítás).
class _InviteCard extends StatelessWidget {
  final BikeTour tour;
  final bool busy;
  final VoidCallback onAccept;
  final VoidCallback? onDecline;

  const _InviteCard({
    required this.tour,
    required this.busy,
    required this.onAccept,
    this.onDecline,
  });

  @override
  Widget build(BuildContext context) {
    final leaderName = tour.leader?.displayName ?? 'Ismeretlen';
    final declined = tour.myParticipation == 'declined';

    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InitialsAvatar(initials: tour.initials),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tour.title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tour.routeLabel,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF616161),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Meghívott: $leaderName • ${tour.memberCount} résztvevő',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade700,
                      ),
                    ),
                  ],
                ),
              ),
              if (declined) const InfoChip('Elutasítva'),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (onDecline != null) ...[
                Expanded(
                  child: OutlinedButton(
                    key: Key('declineInvite_${tour.id}'),
                    style: _outlinedButtonStyle(),
                    onPressed: busy ? null : onDecline,
                    child: const Text(
                      'ELUTASÍTÁS',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: ElevatedButton.icon(
                  key: Key('acceptInvite_${tour.id}'),
                  style: _amberButtonStyle(),
                  onPressed: busy ? null : onAccept,
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: const Text(
                    'ELFOGADÁS',
                    style: TextStyle(fontWeight: FontWeight.bold),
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

/// Egy saját túra kártyája (státusz, szerep, műveletek).
class _TourCard extends StatelessWidget {
  final BikeTour tour;
  final bool busy;
  final VoidCallback onStart;
  final VoidCallback onOpen;
  final VoidCallback onDelete;
  final VoidCallback onLeave;

  const _TourCard({
    required this.tour,
    required this.busy,
    required this.onStart,
    required this.onOpen,
    required this.onDelete,
    required this.onLeave,
  });

  @override
  Widget build(BuildContext context) {
    // A vezető a mentett/ütemezett túrát indíthatja, az aktívat megnyithatja.
    final canStart = tour.isLeader && !tour.isActive && !tour.isFinished;
    final canOpen = tour.isActive;
    // A résztvevő az aktív túrát nyithatja meg, és amíg nem zárult le, kiléphet.
    final canLeave = !tour.isLeader && !tour.isFinished;
    final pendingInvites = tour.members
        .where((member) => member.isInvited)
        .length;

    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InitialsAvatar(initials: tour.initials),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tour.title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tour.routeLabel,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF616161),
                      ),
                    ),
                  ],
                ),
              ),
              _StatusChip(tour.status),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              InfoChip(tour.isLeader ? 'Vezető' : 'Résztvevő'),
              InfoChip('${tour.acceptedCount} résztvevő'),
              if (pendingInvites > 0) InfoChip('$pendingInvites meghívva'),
              if (tour.scheduledAt != null)
                InfoChip('Időpont: ${_formatScheduledAt(tour.scheduledAt!)}'),
            ],
          ),
          if (canStart || canOpen || canLeave || tour.isLeader) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (canStart)
                  Expanded(
                    child: ElevatedButton.icon(
                      key: Key('startTour_${tour.id}'),
                      style: _amberButtonStyle(),
                      onPressed: busy ? null : onStart,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text(
                        'INDÍTÁS',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  )
                else if (canOpen)
                  Expanded(
                    child: ElevatedButton.icon(
                      key: Key('openTour_${tour.id}'),
                      style: _amberButtonStyle(),
                      onPressed: busy ? null : onOpen,
                      icon: const Icon(Icons.navigation_rounded),
                      label: const Text(
                        'MEGNYITÁS',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                if ((canStart || canOpen) && (tour.isLeader || canLeave))
                  const SizedBox(width: 10),
                if (tour.isLeader)
                  OutlinedButton(
                    key: Key('deleteTour_${tour.id}'),
                    style: _outlinedButtonStyle(
                      foreground: Colors.red.shade800,
                      border: Colors.red.shade200,
                    ),
                    onPressed: busy ? null : onDelete,
                    child: const Text(
                      'TÖRLÉS',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  )
                else if (canLeave)
                  OutlinedButton(
                    key: Key('leaveTour_${tour.id}'),
                    style: _outlinedButtonStyle(),
                    onPressed: busy ? null : onLeave,
                    child: const Text(
                      'KILÉPÉS',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// A túra státusz címkéje (Tervezet / Ütemezve / Aktív / Befejezett).
class _StatusChip extends StatelessWidget {
  final String status;

  const _StatusChip(this.status);

  @override
  Widget build(BuildContext context) {
    final style = _statusStyle(status);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: style.background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        style.label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: style.foreground,
        ),
      ),
    );
  }
}
