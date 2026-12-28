import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moto_konvoj/models/member_position.dart';
import 'package:moto_konvoj/services/api_client.dart';
import 'package:moto_konvoj/services/positions_service.dart';
import 'package:moto_konvoj/services/tour_realtime.dart';

void main() {
  group('MemberPosition', () {
    test('a JSON válaszból parse-olja a pozíciót', () {
      final MemberPosition position = MemberPosition.fromJson(<String, dynamic>{
        'userId': 'u1',
        'displayName': 'Kiss Pista',
        'lat': 46.6915,
        'lng': 21.084,
        'speedMps': 12.5,
        'heading': 90.0,
        'recordedAt': '2026-12-28T12:00:00.000Z',
      });

      expect(position.userId, 'u1');
      expect(position.displayName, 'Kiss Pista');
      expect(position.lat, closeTo(46.6915, 1e-6));
      expect(position.lng, closeTo(21.084, 1e-6));
      expect(position.point.latitude, closeTo(46.6915, 1e-6));
      expect(position.point.longitude, closeTo(21.084, 1e-6));
      expect(position.speedMps, 12.5);
      expect(position.heading, 90.0);
      expect(position.recordedAt?.year, 2026);
    });

    test('hiányzó opcionális mezőkkel is működik', () {
      final MemberPosition position = MemberPosition.fromJson(<String, dynamic>{
        'userId': 'u2',
        'lat': 47.0,
        'lng': 19.0,
      });

      expect(position.displayName, isNull);
      expect(position.speedMps, isNull);
      expect(position.heading, isNull);
      expect(position.recordedAt, isNull);
    });
  });

  group('PositionsService', () {
    test(
      'a saját pozíciót POST-tal küldi fel, az ismeretlen irányt kihagyja',
      () async {
        late http.Request sent;
        final client = ApiClient(
          httpClient: MockClient((http.Request request) async {
            sent = request;
            return http.Response(
              jsonEncode(<String, dynamic>{
                'position': <String, dynamic>{
                  'userId': 'me',
                  'lat': 46.7,
                  'lng': 21.1,
                },
              }),
              201,
            );
          }),
          baseUrl: 'http://test/api',
        );

        final service = PositionsService(client);
        await service.sendPosition(
          't1',
          lat: 46.7,
          lng: 21.1,
          speedMps: 8.0,
          heading: -1,
        );

        expect(sent.method, 'POST');
        expect(sent.url.toString(), 'http://test/api/tours/t1/positions');

        final body = jsonDecode(sent.body) as Map<String, dynamic>;
        expect(body['lat'], 46.7);
        expect(body['lng'], 21.1);
        expect(body['speedMps'], 8.0);
        expect(body.containsKey('heading'), isFalse);
      },
    );

    test('a legutóbbi pozíciókat GET-tel kéri le és parse-olja', () async {
      late http.Request sent;
      final client = ApiClient(
        httpClient: MockClient((http.Request request) async {
          sent = request;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'positions': <Map<String, dynamic>>[
                <String, dynamic>{
                  'userId': 'u1',
                  'displayName': 'Kiss Pista',
                  'lat': 46.7,
                  'lng': 21.1,
                },
                <String, dynamic>{
                  'userId': 'u2',
                  'displayName': 'Nagy Anna',
                  'lat': 46.8,
                  'lng': 21.2,
                  'heading': 180.0,
                },
              ],
            }),
            200,
            headers: <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }),
        baseUrl: 'http://test/api',
      );

      final service = PositionsService(client);
      final positions = await service.fetchPositions('t1');

      expect(sent.method, 'GET');
      expect(sent.url.toString(), 'http://test/api/tours/t1/positions');
      expect(positions, hasLength(2));
      expect(positions.first.userId, 'u1');
      expect(positions.first.displayName, 'Kiss Pista');
      expect(positions.last.heading, 180.0);
    });
  });

  group('TourRealtime', () {
    test('az API címéből a Socket.io gyökér-URL-jét számolja', () {
      expect(
        TourRealtime.socketUrlFrom('http://localhost:3000/api'),
        'http://localhost:3000',
      );
      expect(
        TourRealtime.socketUrlFrom('http://192.168.0.42:3000/api/'),
        'http://192.168.0.42:3000',
      );
      expect(
        TourRealtime.socketUrlFrom('https://example.com/api'),
        'https://example.com',
      );
    });
  });
}
