import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:moto_konvoj/config/map_config.dart';
import 'package:moto_konvoj/services/api_client.dart';
import 'package:moto_konvoj/services/mapbox_service.dart';
import 'package:moto_konvoj/utils/format.dart';

void main() {
  group('MapConfig', () {
    test(
      'a stílus-csempe URL a beállított stílust és a tokent tartalmazza',
      () {
        final String url = MapConfig.tileUrlTemplate;

        expect(url, contains(MapConfig.styleId));
        expect(url, contains('/tiles/512/{z}/{x}/{y}@2x'));
        expect(url, contains('access_token='));
      },
    );

    test('tesztkörnyezetben (dart-define nélkül) nincs beállítva token', () {
      expect(MapConfig.isConfigured, isFalse);
    });
  });

  group('MapboxService', () {
    test(
      'a helykeresés a Geocoding API-t hívja és találatokat ad vissza',
      () async {
        late Uri requested;
        final client = MockClient((http.Request request) async {
          requested = request.url;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'features': <Map<String, dynamic>>[
                <String, dynamic>{
                  'text': 'Eger',
                  'place_name': 'Eger, Heves vármegye, Magyarország',
                  'center': <double>[20.3856, 47.9025],
                },
                <String, dynamic>{
                  'text': 'Egervár',
                  'place_name': 'Egervár, Zala vármegye, Magyarország',
                  'center': <double>[16.85, 46.94],
                },
              ],
            }),
            200,
            headers: <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        });

        final service = MapboxService(
          httpClient: client,
          accessToken: 'pk.test',
        );
        final places = await service.searchPlaces(
          'Eger',
          proximity: const LatLng(47.5, 19.04),
        );

        expect(requested.host, 'api.mapbox.com');
        expect(requested.path, '/geocoding/v5/mapbox.places/Eger.json');
        expect(requested.queryParameters['access_token'], 'pk.test');
        expect(requested.queryParameters['country'], 'hu');
        expect(requested.queryParameters['proximity'], '19.04,47.5');

        expect(places, hasLength(2));
        expect(places.first.name, 'Eger');
        expect(places.first.address, 'Eger, Heves vármegye, Magyarország');
        expect(places.first.coordinates.latitude, closeTo(47.9025, 1e-6));
        expect(places.first.coordinates.longitude, closeTo(20.3856, 1e-6));
      },
    );

    test('token nélkül a keresés üres, az útvonaltervezés hibát dob', () async {
      final service = MapboxService(
        httpClient: MockClient(
          (http.Request request) async => http.Response('{}', 200),
        ),
        accessToken: '',
      );

      expect(service.isConfigured, isFalse);
      expect(await service.searchPlaces('Eger'), isEmpty);

      await expectLater(
        service.directions(
          const LatLng(47.4979, 19.0402),
          const LatLng(47.9025, 20.3856),
        ),
        throwsA(isA<ApiException>()),
      );
    });

    test(
      'az útvonaltervezés a Directions API-t hívja és feldolgozza',
      () async {
        late Uri requested;
        final client = MockClient((http.Request request) async {
          requested = request.url;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'routes': <Map<String, dynamic>>[
                <String, dynamic>{
                  'distance': 165432.4,
                  'duration': 9900.6,
                  'geometry': <String, dynamic>{
                    'type': 'LineString',
                    'coordinates': <List<double>>[
                      <double>[19.0402, 47.4979],
                      <double>[20.0, 47.7],
                      <double>[20.3856, 47.9025],
                    ],
                  },
                },
              ],
            }),
            200,
            headers: <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        });

        final service = MapboxService(
          httpClient: client,
          accessToken: 'pk.test',
        );
        final route = await service.directions(
          const LatLng(47.4979, 19.0402),
          const LatLng(47.9025, 20.3856),
        );

        expect(
          requested.path,
          '/directions/v5/mapbox/driving/19.0402,47.4979;20.3856,47.9025',
        );
        expect(requested.queryParameters['geometries'], 'geojson');
        expect(requested.queryParameters['overview'], 'full');

        // A GeoJSON [hosszúság, szélesség] sorrendet LatLng-be fordítjuk.
        expect(route.points, hasLength(3));
        expect(route.points.first.latitude, closeTo(47.4979, 1e-6));
        expect(route.points.first.longitude, closeTo(19.0402, 1e-6));
        expect(route.distanceM, 165432);
        expect(route.durationS, 9901);
        expect(route.distanceLabel, '165 km');
        expect(route.durationLabel, '2 ó 45 perc');
      },
    );

    test('hibás HTTP válasz esetén ApiException keletkezik', () async {
      final service = MapboxService(
        httpClient: MockClient(
          (http.Request request) async => http.Response(
            '{"message":"Not Authorized - Invalid Token"}',
            401,
          ),
        ),
        accessToken: 'pk.rossz',
      );

      await expectLater(
        service.searchPlaces('Eger'),
        throwsA(
          isA<ApiException>().having(
            (ApiException error) => error.statusCode,
            'statusCode',
            401,
          ),
        ),
      );
    });
  });

  group('format', () {
    test('a távolság és a menetidő olvasható formában jelenik meg', () {
      expect(formatDistance(850), '850 m');
      expect(formatDistance(165432), '165 km');
      expect(formatDistance(12345), '12.3 km');
      expect(formatDuration(2100), '35 perc');
      expect(formatDuration(9900), '2 ó 45 perc');
      expect(formatDuration(7200), '2 ó');
    });
  });
}
