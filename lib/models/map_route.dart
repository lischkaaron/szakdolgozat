import 'package:latlong2/latlong.dart';

import '../utils/format.dart';

/// Egy manőver iránya a Mapbox Directions `maneuver.modifier` / `type` mezőből.
enum ManeuverDirection {
  left,
  right,
  slightLeft,
  slightRight,
  straight,
  uturn,
  arrive,
  depart,
  other,
}

/// Egy lépés a Mapbox Directions útvonalából: a manőver és az utána következő
/// szakasz (a következő manőverig).
class RouteStep {
  const RouteStep({
    required this.direction,
    required this.name,
    required this.maneuver,
    required this.distanceM,
    required this.durationS,
    required this.startDistanceM,
  });

  /// A manőver iránya (balra, jobbra, egyenes, ...).
  final ManeuverDirection direction;

  /// Az útszakasz neve (pl. `Rákóczi út`); lehet üres.
  final String name;

  /// A manőver pontja (ahol a kanyar van).
  final LatLng maneuver;

  /// A lépés hossza (a manővertől a következő manőverig), méterben.
  final int distanceM;

  /// A lépés várható menetideje, másodpercben.
  final int durationS;

  /// Az útvonal elejétől mért távolság a manőverig (méter).
  final double startDistanceM;

  /// Emberi útmutatás a manőverhez (pl. `Fordulj jobbra`).
  String get instruction {
    switch (direction) {
      case ManeuverDirection.left:
        return 'Fordulj balra';
      case ManeuverDirection.right:
        return 'Fordulj jobbra';
      case ManeuverDirection.slightLeft:
        return 'Tartsd kissé balra';
      case ManeuverDirection.slightRight:
        return 'Tartsd kissé jobbra';
      case ManeuverDirection.straight:
        return 'Haladj tovább egyenesen';
      case ManeuverDirection.uturn:
        return 'Fordulj vissza';
      case ManeuverDirection.arrive:
        return 'Megérkezel az úti célhoz';
      case ManeuverDirection.depart:
        return 'Indulj el';
      case ManeuverDirection.other:
        return 'Kövesd az útvonalat';
    }
  }
}

/// A navigáció pillanatnyi állapota: hátralévő táv, idő és a következő manőver.
class NavigationProgress {
  const NavigationProgress({
    required this.distanceAlongM,
    required this.distanceToManeuverM,
    required this.remainingDistanceM,
    required this.remainingDurationS,
    this.nextStep,
  });

  /// Mekkora utat tettünk meg az útvonalból (méter).
  final double distanceAlongM;

  /// Hány méter a következő manőverig.
  final int distanceToManeuverM;

  /// Hátralévő távolság az úti célig (méter).
  final int remainingDistanceM;

  /// Hátralévő várható menetidő (másodperc).
  final int remainingDurationS;

  /// A következő manőver (ha van még).
  final RouteStep? nextStep;
}

/// Egy helykeresési találat a Mapbox Geocoding API-ból.
class PlaceSuggestion {
  const PlaceSuggestion({
    required this.name,
    required this.address,
    required this.coordinates,
  });

  /// A hely rövid neve (pl. `Eger`).
  final String name;

  /// A teljes cím (pl. `Eger, Heves vármegye, Magyarország`).
  final String address;

  /// A hely koordinátája (a térképen ide ülünk rá).
  final LatLng coordinates;
}

/// Valós vezetési útvonal a Mapbox Directions API-ból.
class MapRoute {
  const MapRoute({
    required this.points,
    required this.distanceM,
    required this.durationS,
    this.steps = const <RouteStep>[],
  });

  /// Az útvonal pontjai (a térképen megrajzolható vonal).
  final List<LatLng> points;

  /// Az útvonal lépései (manőverek) a `steps=true` válaszból.
  final List<RouteStep> steps;

  /// Távolság méterben.
  final int distanceM;

  /// Várható menetidő másodpercben.
  final int durationS;

  /// Pl. `165 km`.
  String get distanceLabel => formatDistance(distanceM);

  /// Pl. `2 ó 45 perc`.
  String get durationLabel => formatDuration(durationS);

  /// Van-e megrajzolható geometria.
  bool get hasGeometry => points.length > 1;
}
