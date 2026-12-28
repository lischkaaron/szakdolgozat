import 'package:latlong2/latlong.dart';

import '../utils/format.dart';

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
  });

  /// Az útvonal pontjai (a térképen megrajzolható vonal).
  final List<LatLng> points;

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
