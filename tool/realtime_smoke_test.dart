// Élő backend elleni valós idejű füstteszt: a Flutter kliens service-eivel
// ellenőrzi a Socket.io kézbesítést és a pozíció-végpontokat.
// Futtatás: dart run tool/realtime_smoke_test.dart  (a backend fusson közben)
// ignore_for_file: avoid_print

import 'dart:async';

import 'package:moto_konvoj/models/member_position.dart';
import 'package:moto_konvoj/services/api_client.dart';
import 'package:moto_konvoj/services/http_auth_api.dart';
import 'package:moto_konvoj/services/positions_service.dart';
import 'package:moto_konvoj/services/tour_realtime.dart';
import 'package:moto_konvoj/services/tours_service.dart';

Future<void> main() async {
  // Anna (a túra vezetője) és Pista (elfogadott résztvevő) kliense.
  final annaClient = ApiClient(baseUrl: 'http://localhost:3000/api');
  final pistaClient = ApiClient(baseUrl: 'http://localhost:3000/api');

  final annaSession = await HttpAuthApi(
    annaClient,
  ).login(email: 'anna@example.com', password: 'titkosJelszo123');
  annaClient.setToken(annaSession.token);

  final pistaSession = await HttpAuthApi(
    pistaClient,
  ).login(email: 'pista@example.com', password: 'titkosJelszo123');
  pistaClient.setToken(pistaSession.token);

  final tours = await ToursService(annaClient).fetchTours();
  final tour = tours.firstWhere((item) => item.title.contains('Eger'));
  print('túra: ${tour.title} (${tour.id})');

  // Anna feliratkozik a túra valós idejű csatornájára.
  final realtime = TourRealtime(
    apiBaseUrl: annaClient.baseUrl,
    token: annaSession.token,
  );
  final received = Completer<MemberPosition>();
  final subscription = realtime.positions.listen((MemberPosition position) {
    if (!received.isCompleted) {
      received.complete(position);
    }
  });

  realtime.connect(tour.id);
  print(
    'socket kapcsolódás: ${TourRealtime.socketUrlFrom(annaClient.baseUrl)} '
    '(túra szoba: ${tour.id})',
  );
  await Future<void>.delayed(const Duration(seconds: 2));

  // Pista elküldi a pozícióját: a szervernek azonnal tovább kell küldenie.
  await PositionsService(pistaClient).sendPosition(
    tour.id,
    lat: 46.71,
    lng: 21.11,
    speedMps: 8.5,
    heading: 90,
  );
  print('Pista pozíció elküldve (POST /api/tours/:id/positions)');

  final MemberPosition update = await received.future.timeout(
    const Duration(seconds: 6),
  );
  print(
    'position:update érkezett: ${update.displayName} '
    '(${update.lat}, ${update.lng}), irány=${update.heading}',
  );

  final positions = await PositionsService(annaClient).fetchPositions(tour.id);
  print(
    'GET positions: ${positions.length} tag, '
    'legutóbbi: ${positions.last.lat}, ${positions.last.lng}',
  );

  await subscription.cancel();
  realtime.dispose();
  annaClient.close();
  pistaClient.close();
  print('REALTIME SMOKE TEST PASSED');
}
