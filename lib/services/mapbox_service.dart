import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config/map_config.dart';
import '../models/map_route.dart';
import 'api_client.dart';

/// Helykeresés és útvonaltervezés a Mapbox Geocoding és Directions API-val.
///
/// Mindkettő ugyanazzal a `pk.` tokennel működik ([MapConfig.accessToken]).
/// Hibák esetén [ApiException]t dob, hogy a képernyők egységesen tudják
/// kezelni (ugyanúgy, mint a backend hívásait).
class MapboxService {
  MapboxService({http.Client? httpClient, String? accessToken})
    : _http = httpClient ?? http.Client(),
      _accessToken = accessToken ?? MapConfig.accessToken;

  final http.Client _http;
  final String _accessToken;

  /// Van-e használható token (a `MapConfig`-ból, vagy a konstruktorban átadva).
  bool get isConfigured => _accessToken.trim().isNotEmpty;

  static const Duration _timeout = Duration(seconds: 12);

  /// Magyar találatokat kérünk, ha van; külföldi helyekre angolra esik vissza.
  static const String _language = 'hu,en';

  /// Helykeresés: a [query] szövegre adott találatok (max. [limit] darab).
  ///
  /// [proximity] esetén az ahhoz közelebbi találatok kerülnek előre.
  Future<List<PlaceSuggestion>> searchPlaces(
    String query, {
    LatLng? proximity,
    int limit = 5,
  }) async {
    final String trimmed = query.trim();

    if (trimmed.isEmpty || !isConfigured) {
      return const <PlaceSuggestion>[];
    }

    final Uri uri = Uri.https(
      'api.mapbox.com',
      '/geocoding/v5/mapbox.places/${Uri.encodeComponent(trimmed)}.json',
      <String, String>{
        'access_token': _accessToken,
        'language': _language,
        'country': 'hu',
        'limit': '$limit',
        'autocomplete': 'true',
        'types': 'place,locality,region,district,poi,address',
        if (proximity != null)
          'proximity': '${proximity.longitude},${proximity.latitude}',
      },
    );

    final Map<String, dynamic> data = await _getJson(
      uri,
      'A helykeresés nem érhető el',
    );
    final List<dynamic> features =
        data['features'] as List<dynamic>? ?? const <dynamic>[];

    return features
        .whereType<Map<String, dynamic>>()
        .map(_placeFromFeature)
        .whereType<PlaceSuggestion>()
        .toList();
  }

  /// Fordított geokódolás: egy koordinátához tartozó hely neve.
  ///
  /// A tervezőben a térképre kattintva ezzel lehet úti célt választani anélkül,
  /// hogy be kellene írni a hely nevét a keresőbe. A találat koordinátája a
  /// kattintás pontos helye marad.
  Future<PlaceSuggestion?> reverseGeocode(LatLng point) async {
    if (!isConfigured) {
      return null;
    }

    final Uri uri = Uri.https(
      'api.mapbox.com',
      '/geocoding/v5/mapbox.places/${point.longitude},${point.latitude}.json',
      <String, String>{
        'access_token': _accessToken,
        'language': _language,
        'limit': '1',
        'types': 'place,locality,address,poi,region',
      },
    );

    final Map<String, dynamic> data = await _getJson(
      uri,
      'A helymeghatározás nem érhető el',
    );
    final List<dynamic> features =
        data['features'] as List<dynamic>? ?? const <dynamic>[];

    if (features.isEmpty) {
      return null;
    }

    final PlaceSuggestion? place = _placeFromFeature(
      features.first as Map<String, dynamic>,
    );

    if (place == null) {
      return null;
    }

    // A kattintás helyét használjuk célpontnak (a találat közepe eltérhet).
    return PlaceSuggestion(
      name: place.name,
      address: place.address,
      coordinates: point,
    );
  }

  /// Útvonaltervezés [from] és [to] között (vezetési profil).
  Future<MapRoute> directions(LatLng from, LatLng to) async {
    if (!isConfigured) {
      throw ApiException('A térkép nincs beállítva (hiányzó Mapbox token).');
    }

    final String coordinates =
        '${from.longitude},${from.latitude};${to.longitude},${to.latitude}';

    final Uri uri = Uri.https(
      'api.mapbox.com',
      '/directions/v5/mapbox/driving/$coordinates',
      <String, String>{
        'access_token': _accessToken,
        'geometries': 'geojson',
        'overview': 'full',
        'language': _language,
        'steps': 'true',
      },
    );

    final Map<String, dynamic> data = await _getJson(
      uri,
      'Az útvonaltervezés nem érhető el',
    );
    final List<dynamic> routes =
        data['routes'] as List<dynamic>? ?? const <dynamic>[];

    if (routes.isEmpty) {
      throw ApiException('Nem található vezethető útvonal a két hely között.');
    }

    return _routeFromJson(routes.first as Map<String, dynamic>);
  }

  /// A HTTP kliens lezárása (a képernyő megszűnésekor).
  void close() => _http.close();

  Future<Map<String, dynamic>> _getJson(Uri uri, String failureMessage) async {
    final http.Response response;

    try {
      response = await _http.get(uri).timeout(_timeout);
    } on TimeoutException {
      throw ApiException('$failureMessage (időtúllépés).');
    } on Exception {
      throw ApiException('$failureMessage: nincs hálózati kapcsolat.');
    }

    if (response.statusCode != 200) {
      throw ApiException(
        '$failureMessage (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }

    final dynamic decoded = jsonDecode(utf8.decode(response.bodyBytes));

    if (decoded is! Map<String, dynamic>) {
      throw ApiException('$failureMessage: váratlan válasz.');
    }

    return decoded;
  }

  PlaceSuggestion? _placeFromFeature(Map<String, dynamic> feature) {
    final dynamic center = feature['center'];

    if (center is! List || center.length < 2) {
      return null;
    }

    final String name = (feature['text'] as String?)?.trim() ?? '';

    if (name.isEmpty) {
      return null;
    }

    final String address = (feature['place_name'] as String?)?.trim() ?? name;

    return PlaceSuggestion(
      name: name,
      address: address,
      coordinates: LatLng(
        (center[1] as num).toDouble(),
        (center[0] as num).toDouble(),
      ),
    );
  }

  MapRoute _routeFromJson(Map<String, dynamic> json) {
    final dynamic geometry = json['geometry'];
    final List<dynamic> coordinates = geometry is Map<String, dynamic>
        ? geometry['coordinates'] as List<dynamic>? ?? const <dynamic>[]
        : const <dynamic>[];
    final List<LatLng> points = <LatLng>[];

    for (final dynamic point in coordinates) {
      if (point is List && point.length >= 2) {
        points.add(
          LatLng((point[1] as num).toDouble(), (point[0] as num).toDouble()),
        );
      }
    }

    return MapRoute(
      points: points,
      distanceM: (json['distance'] as num?)?.round() ?? 0,
      durationS: (json['duration'] as num?)?.round() ?? 0,
      steps: _stepsFromJson(json),
    );
  }

  /// A Directions API `legs[].steps[]` listájából manőver-lépések.
  ///
  /// Minden lépésnél nyilvántartjuk az útvonal elejétől mért távolságot
  /// (`startDistanceM`), így a jelenlegi pozícióból meg tudjuk mondani, melyik
  /// a következő manőver.
  List<RouteStep> _stepsFromJson(Map<String, dynamic> routeJson) {
    final List<RouteStep> steps = <RouteStep>[];
    final dynamic legs = routeJson['legs'];

    if (legs is! List) {
      return steps;
    }

    double cumulative = 0;

    for (final dynamic leg in legs) {
      if (leg is! Map<String, dynamic>) {
        continue;
      }

      final dynamic legSteps = leg['steps'];

      if (legSteps is! List) {
        continue;
      }

      for (final dynamic rawStep in legSteps) {
        if (rawStep is! Map<String, dynamic>) {
          continue;
        }

        final dynamic maneuver = rawStep['maneuver'];
        final dynamic location = maneuver is Map<String, dynamic>
            ? maneuver['location']
            : null;

        if (location is! List || location.length < 2) {
          continue;
        }

        final double distance = (rawStep['distance'] as num?)?.toDouble() ?? 0;
        final double duration = (rawStep['duration'] as num?)?.toDouble() ?? 0;

        steps.add(
          RouteStep(
            direction: _maneuverDirection(
              type: maneuver is Map<String, dynamic>
                  ? maneuver['type'] as String?
                  : null,
              modifier: maneuver is Map<String, dynamic>
                  ? maneuver['modifier'] as String?
                  : null,
            ),
            name: (rawStep['name'] as String?)?.trim() ?? '',
            maneuver: LatLng(
              (location[1] as num).toDouble(),
              (location[0] as num).toDouble(),
            ),
            distanceM: distance.round(),
            durationS: duration.round(),
            startDistanceM: cumulative,
          ),
        );

        cumulative += distance;
      }
    }

    return steps;
  }

  ManeuverDirection _maneuverDirection({String? type, String? modifier}) {
    if (type == 'arrive') {
      return ManeuverDirection.arrive;
    }
    if (type == 'depart') {
      return ManeuverDirection.depart;
    }

    switch (modifier) {
      case 'left':
      case 'sharp left':
        return ManeuverDirection.left;
      case 'right':
      case 'sharp right':
        return ManeuverDirection.right;
      case 'slight left':
        return ManeuverDirection.slightLeft;
      case 'slight right':
        return ManeuverDirection.slightRight;
      case 'straight':
        return ManeuverDirection.straight;
      case 'uturn':
        return ManeuverDirection.uturn;
      default:
        return ManeuverDirection.other;
    }
  }
}
