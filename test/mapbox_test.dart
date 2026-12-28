import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:moto_konvoj/config/map_config.dart';
import 'package:moto_konvoj/models/map_route.dart';
import 'package:moto_konvoj/services/api_client.dart';
import 'package:moto_konvoj/services/mapbox_service.dart';
import 'package:moto_konvoj/utils/format.dart';
import 'package:moto_konvoj/utils/route_progress.dart';

void main() {
  group('MapConfig', () {
    test(
      'a stílus-csempe URL a beállított stílust és a tokent tartalmazza',
      () {
        final String url = MapConfig.tileUrlTemplate;

        expect(url, contains(MapConfig.styleId));
        expect(url, contains('/tiles/256/{z}/{x}/{y}@2x'));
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
    test(
      'a fordított geokódolás a kattintott pont nevét adja vissza',
      () async {
        late Uri requested;
        final client = MockClient((http.Request request) async {
          requested = request.url;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'features': <Map<String, dynamic>>[
                <String, dynamic>{
                  'text': 'Békéscsaba',
                  'place_name': 'Békéscsaba, Békés vármegye, Magyarország',
                  'center': <double>[21.09, 46.68],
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
        final place = await service.reverseGeocode(const LatLng(46.68, 21.09));

        expect(requested.path, contains('/geocoding/v5/mapbox.places/21.09'));
        expect(requested.path, contains('46.68.json'));
        expect(requested.queryParameters['limit'], '1');

        expect(place, isNotNull);
        expect(place!.name, 'Békéscsaba');
        expect(place.address, 'Békéscsaba, Békés vármegye, Magyarország');
        // A kattintás pontos helye marad az úti cél.
        expect(place.coordinates.latitude, 46.68);
        expect(place.coordinates.longitude, 21.09);
      },
    );

    test('a Directions válaszból a manőver-lépések is bekerülnek', () async {
      late Uri requested;
      final client = MockClient((http.Request request) async {
        requested = request.url;
        return http.Response(
          jsonEncode(<String, dynamic>{
            'routes': <Map<String, dynamic>>[
              <String, dynamic>{
                'distance': 20000.0,
                'duration': 1200.0,
                'geometry': <String, dynamic>{
                  'type': 'LineString',
                  'coordinates': <List<double>>[
                    <double>[19.0, 47.0],
                    <double>[19.1, 47.1],
                  ],
                },
                'legs': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'steps': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'name': 'Kossuth utca',
                        'distance': 5000.0,
                        'duration': 300.0,
                        'maneuver': <String, dynamic>{
                          'type': 'depart',
                          'modifier': 'right',
                          'location': <double>[19.0, 47.0],
                        },
                      },
                      <String, dynamic>{
                        'name': 'Fő út',
                        'distance': 15000.0,
                        'duration': 900.0,
                        'maneuver': <String, dynamic>{
                          'type': 'turn',
                          'modifier': 'left',
                          'location': <double>[19.1, 47.0],
                        },
                      },
                      <String, dynamic>{
                        'name': '',
                        'distance': 0.0,
                        'duration': 0.0,
                        'maneuver': <String, dynamic>{
                          'type': 'arrive',
                          'modifier': 'straight',
                          'location': <double>[19.1, 47.1],
                        },
                      },
                    ],
                  },
                ],
              },
            ],
          }),
          200,
          headers: <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });

      final service = MapboxService(httpClient: client, accessToken: 'pk.test');
      final MapRoute route = await service.directions(
        const LatLng(47.0, 19.0),
        const LatLng(47.1, 19.1),
      );

      expect(requested.queryParameters['steps'], 'true');
      expect(route.steps, hasLength(3));

      expect(route.steps[0].direction, ManeuverDirection.depart);
      expect(route.steps[0].startDistanceM, 0);

      expect(route.steps[1].direction, ManeuverDirection.left);
      expect(route.steps[1].name, 'Fő út');
      expect(route.steps[1].startDistanceM, 5000);
      expect(route.steps[1].instruction, 'Fordulj balra');
      expect(route.steps[1].maneuver.latitude, closeTo(47.0, 1e-6));

      expect(route.steps[2].direction, ManeuverDirection.arrive);
      expect(route.steps[2].startDistanceM, 20000);
      expect(route.steps[2].instruction, 'Megérkezel az úti célhoz');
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

  group('route_progress', () {
    const MapRoute route = MapRoute(
      points: <LatLng>[
        LatLng(47.0, 19.0),
        LatLng(47.0, 19.1),
        LatLng(47.1, 19.1),
      ],
      distanceM: 18660,
      durationS: 1200,
      steps: <RouteStep>[
        RouteStep(
          direction: ManeuverDirection.depart,
          name: 'Indulás út',
          maneuver: LatLng(47.0, 19.0),
          distanceM: 7570,
          durationS: 500,
          startDistanceM: 0,
        ),
        RouteStep(
          direction: ManeuverDirection.left,
          name: 'Fő utca',
          maneuver: LatLng(47.0, 19.1),
          distanceM: 11100,
          durationS: 700,
          startDistanceM: 7570,
        ),
        RouteStep(
          direction: ManeuverDirection.arrive,
          name: '',
          maneuver: LatLng(47.1, 19.1),
          distanceM: 0,
          durationS: 0,
          startDistanceM: 18670,
        ),
      ],
    );

    test('a pozíció az útvonal elején: az első kanyar a következő manőver', () {
      final projected = projectOnRoute(route.points, const LatLng(47.0, 19.01));

      // ~0,01 fok hosszúság a 47. szélességi körön ≈ 760 m.
      expect(projected.alongM, closeTo(760, 80));
      expect(projected.offRouteM, lessThan(50));

      final NavigationProgress progress = navigationProgress(
        route,
        projected.alongM,
      );

      expect(progress.nextStep?.direction, ManeuverDirection.left);
      expect(progress.nextStep?.name, 'Fő utca');
      expect(progress.distanceToManeuverM, closeTo(6800, 200));
      expect(progress.remainingDistanceM, closeTo(17900, 300));
      expect(progress.remainingDurationS, closeTo(1150, 30));
    });

    test('a kanyar után a következő manőver az érkezés', () {
      final NavigationProgress progress = navigationProgress(route, 9000);

      expect(progress.nextStep?.direction, ManeuverDirection.arrive);
      expect(progress.distanceToManeuverM, closeTo(9670, 5));
    });

    test('az útvonal végén nincs következő manőver, a hátralévő idő 0', () {
      final NavigationProgress progress = navigationProgress(route, 18660);

      expect(progress.nextStep, isNull);
      expect(progress.remainingDistanceM, 0);
      expect(progress.remainingDurationS, 0);
    });
  });
}
