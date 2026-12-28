/// Távolság olvasható formában (pl. `165 km`, `850 m`).
String formatDistance(int meters) {
  if (meters < 1000) {
    return '$meters m';
  }

  final km = meters / 1000;
  return '${km.toStringAsFixed(km >= 100 ? 0 : 1)} km';
}

/// Menetidő olvasható formában (pl. `2 ó 45 perc`, `35 perc`).
String formatDuration(int seconds) {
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

/// Koordináta olvasható formában (pl. `47.4979, 19.0402`).
String formatLatLng(double lat, double lng) {
  return '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}';
}
