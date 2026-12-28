import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../models/map_route.dart';

const double _earthRadiusM = 6371000;

/// Két pont távolsága méterben (haversine-képlet).
double distanceMeters(LatLng a, LatLng b) {
  final double lat1 = a.latitude * math.pi / 180;
  final double lat2 = b.latitude * math.pi / 180;
  final double dLat = lat2 - lat1;
  final double dLng = (b.longitude - a.longitude) * math.pi / 180;

  final double h =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1) * math.cos(lat2) * math.sin(dLng / 2) * math.sin(dLng / 2);

  return 2 * _earthRadiusM * math.asin(math.min(1, math.sqrt(h)));
}

/// A [position] vetítése az útvonalra.
///
/// Visszaadja az útvonal menti távolságot a legközelebbi pontig (`alongM`),
/// és hogy a pozíció milyen messze van az útvonaltól (`offRouteM`).
({double alongM, double offRouteM}) projectOnRoute(
  List<LatLng> route,
  LatLng position,
) {
  if (route.isEmpty) {
    return (alongM: 0, offRouteM: 0);
  }

  if (route.length == 1) {
    return (alongM: 0, offRouteM: distanceMeters(route.first, position));
  }

  double cumulative = 0;
  double bestAlong = 0;
  double bestOff = double.infinity;

  for (int i = 0; i < route.length - 1; i++) {
    final LatLng a = route[i];
    final LatLng b = route[i + 1];
    final double segmentLength = distanceMeters(a, b);

    // Helyi síkú vetítés: a hosszúsági fokokat cos(szélesség)-gel skálázzuk.
    final double kx = math.cos(a.latitude * math.pi / 180);
    final double ax = a.longitude * kx;
    final double ay = a.latitude;
    final double bx = b.longitude * kx;
    final double by = b.latitude;
    final double px = position.longitude * kx;
    final double py = position.latitude;

    final double dx = bx - ax;
    final double dy = by - ay;
    final double lengthSq = dx * dx + dy * dy;

    double t = 0;
    if (lengthSq > 0) {
      t = (((px - ax) * dx + (py - ay) * dy) / lengthSq).clamp(0.0, 1.0);
    }

    final LatLng projected = LatLng(
      a.latitude + (b.latitude - a.latitude) * t,
      a.longitude + (b.longitude - a.longitude) * t,
    );
    final double offRoute = distanceMeters(projected, position);

    if (offRoute < bestOff) {
      bestOff = offRoute;
      bestAlong = cumulative + segmentLength * t;
    }

    cumulative += segmentLength;
  }

  return (alongM: bestAlong, offRouteM: bestOff);
}

/// A navigáció pillanatnyi állapota az útvonal menti távolság alapján.
///
/// A következő manőver az első olyan lépés, amelynek manőverpontja még előttünk
/// van; a hátralévő időt a hátralévő táv arányában számoljuk.
NavigationProgress navigationProgress(MapRoute route, double alongM) {
  final double total = route.distanceM > 0 ? route.distanceM.toDouble() : 0;
  final double remaining = math.max(0, total - alongM);

  RouteStep? nextStep;
  double? maneuverDistance;

  // Az útvonal végén (megérkezéskor) már nincs következő manőver.
  if (remaining > 0) {
    for (final RouteStep step in route.steps) {
      if (step.startDistanceM > alongM + 1) {
        nextStep = step;
        maneuverDistance = step.startDistanceM;
        break;
      }
    }
  }

  final double ratio = total > 0 ? (remaining / total).clamp(0.0, 1.0) : 0.0;

  return NavigationProgress(
    distanceAlongM: alongM,
    distanceToManeuverM: maneuverDistance == null
        ? 0
        : math.max(0, (maneuverDistance - alongM).round()),
    remainingDistanceM: remaining.round(),
    remainingDurationS: (route.durationS * ratio).round(),
    nextStep: nextStep,
  );
}
