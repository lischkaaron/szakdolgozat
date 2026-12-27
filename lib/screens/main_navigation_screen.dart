import 'package:flutter/material.dart';

import '../models/tour.dart';
import 'community_screen.dart';
import 'main_screen.dart';
import 'planner_screen.dart';
import 'profile_screen.dart';
import 'tours_screen.dart';

// A 4 fő képernyőt összefogó alsó navigáció (bejelentkezés után).
class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  /// A kiválasztott fül: 0 = tervezés, 1 = túráim, 2 = közösség, 3 = profil.
  int _currentIndex = 0;

  /// Az éppen megnyitott túra. Ha nem null, csak a túra képernyő látszik,
  /// alsó navigáció nélkül.
  BikeTour? _activeTour;

  // A tervező "TÚRA INDÍTÁSA" gombja és a "Túráim" fül "INDÍTÁS" /
  // "MEGNYITÁS" gombjai hívják meg a backendről kapott túrával.
  void _openTour(BikeTour tour) {
    setState(() {
      _activeTour = tour;
    });
  }

  // A túra befejezése (vezető) vagy a túra nézet elhagyása (résztvevő) után
  // a "Túráim" fülre térünk vissza, ahol a friss státusz látszik.
  void _endTour() {
    setState(() {
      _activeTour = null;
      _currentIndex = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Túra közben eltűnik az alsó navigációs sáv.
    final BikeTour? activeTour = _activeTour;

    if (activeTour != null) {
      return MapConvoyScreen(tour: activeTour, onEndTour: _endTour);
    }

    // A 4 fő nézet: tervezés, túráim, közösség és profil.
    final List<Widget> screens = <Widget>[
      TourPlannerScreen(onStartTour: _openTour),
      ToursScreen(onOpenTour: _openTour),
      const CommunityScreen(),
      const ProfileScreen(),
    ];

    return Scaffold(
      body: screens[_currentIndex],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) {
          setState(() {
            _currentIndex = index;
          });
        },
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.white,
        selectedItemColor: Colors.amber,
        unselectedItemColor: Colors.grey,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.route_rounded),
            label: 'Tervezés',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.tour_rounded),
            label: 'Túráim',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.group_rounded),
            label: 'Közösség',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_rounded),
            label: 'Profil',
          ),
        ],
      ),
    );
  }
}
