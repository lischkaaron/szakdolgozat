import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:moto_konvoj/screens/main_navigation_screen.dart';
import 'package:moto_konvoj/services/api_client.dart';
import 'package:moto_konvoj/services/friends_service.dart';
import 'package:moto_konvoj/services/groups_service.dart';
import 'package:moto_konvoj/services/positions_service.dart';
import 'package:moto_konvoj/services/tours_service.dart';

/// Memóriabeli "backend" a tervező és a "Túráim" fül widget tesztjeihez.
///
/// A barát- és csoportlistát, valamint a túra létrehozását, módosítását,
/// törlését és a meghívások megválaszolását szolgálja ki, így a teljes
/// folyamat végigjárható valós service-eken keresztül.
class _PlannerBackend {
  final List<String> calls = <String>[];
  final List<Map<String, dynamic>> tours = <Map<String, dynamic>>[];

  Map<String, dynamic>? lastTourBody;
  String? lastTourPatchId;
  Map<String, dynamic>? lastTourPatchBody;
  Map<String, dynamic>? lastInviteResponseBody;

  http.Client get client => MockClient(_handle);

  Future<http.Response> _handle(http.Request request) async {
    final path = request.url.path;
    final method = request.method;
    calls.add('$method $path');

    Map<String, dynamic> body() {
      if (request.body.isEmpty) {
        return <String, dynamic>{};
      }
      return jsonDecode(request.body) as Map<String, dynamic>;
    }

    if (method == 'GET' && path == '/api/friends') {
      return _json(<String, dynamic>{
        'friends': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'f1',
            'displayName': 'Kovács Ádám',
            'email': 'adam@example.com',
            'motorcycle': 'BMW R1250GS',
          },
        ],
      });
    }

    if (method == 'GET' && path == '/api/groups') {
      return _json(<String, dynamic>{
        'groups': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'g1',
            'name': 'Betyár Riders Klub',
            'ownerId': 'me',
            'memberCount': 1,
            'myRole': 'owner',
            'members': <Map<String, dynamic>>[
              <String, dynamic>{
                'userId': 'me',
                'displayName': 'Smoke Anna',
                'role': 'owner',
                'isSelf': true,
              },
            ],
          },
        ],
      });
    }

    if (method == 'GET' && path == '/api/tours') {
      return _json(<String, dynamic>{'tours': tours});
    }

    if (method == 'POST' && path == '/api/tours') {
      lastTourBody = body();
      final tour = _tourJson(lastTourBody!);
      tours.add(tour);
      return _json(<String, dynamic>{'tour': tour}, status: 201);
    }

    // PATCH / DELETE /api/tours/:id
    final tourMatch = RegExp(r'^/api/tours/([^/]+)$').firstMatch(path);

    if (tourMatch != null) {
      final tourId = tourMatch.group(1)!;
      final tour = _findTour(tourId);

      if (tour == null) {
        return _error('A túra nem található.', status: 404);
      }

      if (method == 'PATCH') {
        lastTourPatchId = tourId;
        lastTourPatchBody = body();
        if (lastTourPatchBody!['status'] != null) {
          tour['status'] = lastTourPatchBody!['status'];
        }
        if (lastTourPatchBody!['title'] != null) {
          tour['title'] = lastTourPatchBody!['title'];
        }
        return _json(<String, dynamic>{'tour': tour});
      }

      if (method == 'DELETE') {
        tours.remove(tour);
        return http.Response('', 204);
      }
    }

    // PATCH /api/tours/:id/members/me és DELETE /api/tours/:id/members/:userId
    final memberMatch = RegExp(r'^/api/tours/([^/]+)/members/([^/]+)$')
        .firstMatch(path);

    if (memberMatch != null) {
      final tourId = memberMatch.group(1)!;
      final userId = memberMatch.group(2)!;
      final tour = _findTour(tourId);

      if (tour == null) {
        return _error('A túra nem található.', status: 404);
      }

      final members = (tour['members'] as List<dynamic>)
          .cast<Map<String, dynamic>>();

      if (method == 'PATCH' && userId == 'me') {
        lastInviteResponseBody = body();
        final self = members.firstWhere((member) => member['isSelf'] == true);
        self['status'] = lastInviteResponseBody!['status'];
        tour['myStatus'] = self['status'];
        return _json(<String, dynamic>{'tour': tour});
      }

      if (method == 'DELETE') {
        members.removeWhere((member) => member['userId'] == userId);
        tour['memberCount'] = members.length;

        if (userId == 'me') {
          tours.remove(tour);
        }
        return http.Response('', 204);
      }
    }

    return _error('Nem támogatott kérés: $method $path');
  }

  Map<String, dynamic>? _findTour(String id) {
    for (final tour in tours) {
      if (tour['id'] == id) {
        return tour;
      }
    }
    return null;
  }

  http.Response _error(String message, {int status = 400}) {
    return _json(<String, dynamic>{
      'error': <String, dynamic>{'message': message},
    }, status: status);
  }

  /// Túra előkészítése a listához (pl. beérkező meghívás vagy mentett túra).
  Map<String, dynamic> addTour({
    required String id,
    required String title,
    String originName = 'Szeged',
    String destinationName = 'Tokaj',
    String status = 'planned',
    String myRole = 'leader',
    String myStatus = 'accepted',
    List<Map<String, dynamic>> members = const <Map<String, dynamic>>[],
  }) {
    final tour = <String, dynamic>{
      'id': id,
      'title': title,
      'originName': originName,
      'destinationName': destinationName,
      'status': status,
      'createdBy': myRole == 'leader' ? 'me' : 'leader-1',
      'memberCount': members.length,
      'myRole': myRole,
      'myStatus': myStatus,
      'members': members,
      'createdAt': '2026-11-10T08:00:00.000Z',
      'updatedAt': '2026-11-10T08:00:00.000Z',
    };

    tours.add(tour);
    return tour;
  }

  Map<String, dynamic> _tourJson(Map<String, dynamic> payload) {
    final members = <Map<String, dynamic>>[
      <String, dynamic>{
        'userId': 'me',
        'displayName': 'Smoke Anna',
        'role': 'leader',
        'status': 'accepted',
        'isSelf': true,
      },
    ];

    for (final id
        in payload['inviteUserIds'] as List<dynamic>? ?? const <dynamic>[]) {
      members.add(<String, dynamic>{
        'userId': id,
        'displayName': 'Kovács Ádám',
        'role': 'member',
        'status': 'invited',
        'isSelf': false,
      });
    }

    return <String, dynamic>{
      'id': 't${tours.length + 1}',
      'title': payload['title'] ?? 'Jelenlegi hely ➔ Eger',
      'originName': payload['originName'],
      'destinationName': payload['destinationName'],
      'status': payload['status'],
      'createdBy': 'me',
      'memberCount': members.length,
      'myRole': 'leader',
      'myStatus': 'accepted',
      'members': members,
      'createdAt': '2026-11-14T10:00:00.000Z',
      'updatedAt': '2026-11-14T10:00:00.000Z',
    };
  }

  http.Response _json(Map<String, dynamic> data, {int status = 200}) {
    return http.Response(
      jsonEncode(data),
      status,
      headers: <String, String>{'content-type': 'application/json'},
    );
  }
}

/// Egy résztvevő a memóriabeli backendben.
Map<String, dynamic> _tourMember(
  String userId,
  String displayName, {
  String role = 'member',
  String status = 'accepted',
  bool isSelf = false,
}) {
  return <String, dynamic>{
    'userId': userId,
    'displayName': displayName,
    'role': role,
    'status': status,
    'isSelf': isSelf,
  };
}

Widget _buildApp(_PlannerBackend backend) {
  final client = ApiClient(
    httpClient: backend.client,
    baseUrl: 'http://test/api',
  );

  return MultiProvider(
    providers: [
      Provider<FriendsService>.value(value: FriendsService(client)),
      Provider<GroupsService>.value(value: GroupsService(client)),
      Provider<ToursService>.value(value: ToursService(client)),
      Provider<PositionsService>.value(value: PositionsService(client)),
      Provider<ApiClient>.value(value: client),
    ],
    child: const MaterialApp(home: MainNavigationScreen()),
  );
}

void main() {
  testWidgets('Az alsó navigáció 4 fület mutat, a tervezés térképpel indul', (
    WidgetTester tester,
  ) async {
    final backend = _PlannerBackend();
    await tester.pumpWidget(_buildApp(backend));
    await tester.pumpAndSettle();

    // Négy fül: tervezés, túráim, közösség, profil.
    expect(find.text('Tervezés'), findsOneWidget);
    expect(find.text('Túráim'), findsOneWidget);
    expect(find.text('Közösség'), findsOneWidget);
    expect(find.text('Profil'), findsOneWidget);
    expect(find.text('Túra / Térkép'), findsNothing);

    // A tervezés első lépése csak térkép + úti cél keresősáv.
    expect(find.text('Hová szeretnél menni?'), findsOneWidget);
    expect(find.text('HONNAN INDULUNK?'), findsNothing);
    expect(find.text('TÚRA INDÍTÁSA'), findsNothing);
  });

  testWidgets('Úti cél után indulás választható, majd elindítható a túra', (
    WidgetTester tester,
  ) async {
    final backend = _PlannerBackend();
    await tester.pumpWidget(_buildApp(backend));
    await tester.pumpAndSettle();

    // Úti cél keresése a felső keresősávban.
    await tester.tap(find.byKey(const Key('destinationSearchField')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('destinationSearchField')),
      'Eger',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Eger'));
    await tester.pumpAndSettle();

    // Megjelenik a honnan választó, alapból a jelenlegi tartózkodási hely.
    expect(find.text('HONNAN INDULUNK?'), findsOneWidget);
    expect(find.text('Jelenlegi tartózkodási hely'), findsOneWidget);
    expect(find.text('TOVÁBB A TERVEZÉSHEZ'), findsOneWidget);

    await tester.tap(find.text('TOVÁBB A TERVEZÉSHEZ'));
    await tester.pumpAndSettle();

    // Az útvonal a kiválasztott indulással és úti céllal jelenik meg.
    expect(find.text('KIVÁLASZTOTT ÚTVONAL'), findsOneWidget);
    expect(find.text('Jelenlegi hely ➔ Eger'), findsOneWidget);

    // AI elemzés, majd a túra indítása a tervezés végén.
    await tester.scrollUntilVisible(
      find.text('ÚTVONAL AI ELEMZÉSE'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('ÚTVONAL AI ELEMZÉSE'));
    await tester.pumpAndSettle();
    expect(find.text('AI által javasolt megállók:'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('TÚRA INDÍTÁSA'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('TÚRA INDÍTÁSA'));
    await tester.pumpAndSettle();

    // A túra a backendre is elmentődik, aktív státusszal.
    expect(backend.calls.contains('POST /api/tours'), isTrue);
    expect(backend.lastTourBody?['status'], 'active');
    expect(backend.lastTourBody?['destinationName'], 'Eger');

    // Túra közben eltűnik az alsó navigáció, a felső sáv az útvonalat mutatja.
    expect(find.text('Tervezés'), findsNothing);
    expect(find.text('ÉRKEZÉS'), findsOneWidget);
    expect(find.text('Vezető: Smoke Anna • 1 résztvevő'), findsOneWidget);
    expect(find.text('Jelenlegi hely'), findsWidgets);
    expect(find.text('Eger'), findsWidgets);

    // Az X gomb megerősítést kér; MÉGSE esetén a túra folytatódik.
    await tester.tap(find.byTooltip('Túra befejezése'));
    await tester.pumpAndSettle();
    expect(find.text('Biztosan be akarod fejezni a túrát?'), findsOneWidget);

    await tester.tap(find.text('MÉGSE'));
    await tester.pumpAndSettle();
    expect(find.text('ÉRKEZÉS'), findsOneWidget);

    // Megerősítés után a backendre is elmentődik a befejezés, és a "Túráim"
    // fülre térünk vissza, ahol a túra már befejezettként látszik.
    await tester.tap(find.byTooltip('Túra befejezése'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TÚRA BEFEJEZÉSE'));
    await tester.pumpAndSettle();

    expect(backend.lastTourPatchId, 't1');
    expect(backend.lastTourPatchBody?['status'], 'finished');
    expect(find.text('ÉRKEZÉS'), findsNothing);
    expect(find.text('Tervezés'), findsOneWidget);
    expect(find.text('Saját túráim (1)'), findsOneWidget);
    expect(find.text('Befejezett'), findsOneWidget);
  });

  testWidgets('Az úti cél utólag is módosítható a keresősávból', (
    WidgetTester tester,
  ) async {
    final backend = _PlannerBackend();
    await tester.pumpWidget(_buildApp(backend));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('destinationSearchField')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('destinationSearchField')),
      'Eger',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Eger'));
    await tester.pumpAndSettle();

    expect(find.text('Úti cél: Eger'), findsOneWidget);
    expect(find.text('HONNAN INDULUNK?'), findsOneWidget);

    // Újabb koppintás a keresősávra: a találatok a lap fölött jelennek meg.
    await tester.tap(find.byKey(const Key('destinationSearchField')));
    await tester.pumpAndSettle();

    expect(find.text('TALÁLATOK'), findsOneWidget);
    expect(find.text('NÉPSZERŰ ÚTI CÉLOK'), findsNothing);

    await tester.enterText(
      find.byKey(const Key('destinationSearchField')),
      'Tokaj',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Tokaj'));
    await tester.pumpAndSettle();

    // Az új úti cél jelenik meg a lapon, a korábbi eltűnik.
    expect(find.text('Úti cél: Tokaj'), findsOneWidget);
    expect(find.text('Úti cél: Eger'), findsNothing);
  });

  testWidgets('Kis kijelzőn is elfér a tervező, billentyűzettel együtt', (
    WidgetTester tester,
  ) async {
    // Tipikus telefonos kijelző.
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    final backend = _PlannerBackend();
    await tester.pumpWidget(_buildApp(backend));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('destinationSearchField')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('destinationSearchField')),
      'Eger',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Eger'));
    await tester.pumpAndSettle();

    expect(find.text('HONNAN INDULUNK?'), findsOneWidget);

    // Billentyűzet: a lapnak ilyenkor is görgethetőnek kell maradnia.
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('originSearchField')),
      'Budapest',
    );
    await tester.pumpAndSettle();

    // Billentyűzet elrejtése, majd tovább a tervezésre.
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();

    await tester.tap(find.text('TOVÁBB A TERVEZÉSHEZ'));
    await tester.pumpAndSettle();

    expect(find.text('KIVÁLASZTOTT ÚTVONAL'), findsOneWidget);
    expect(find.text('Budapest ➔ Eger'), findsOneWidget);
  });

  testWidgets('A túra mentése a kiválasztott barátokkal a backendre kerül', (
    WidgetTester tester,
  ) async {
    final backend = _PlannerBackend();
    await tester.pumpWidget(_buildApp(backend));
    await tester.pumpAndSettle();

    // Úti cél és indulás, majd AI elemzés.
    await tester.tap(find.byKey(const Key('destinationSearchField')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('destinationSearchField')),
      'Eger',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Eger'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TOVÁBB A TERVEZÉSHEZ'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('ÚTVONAL AI ELEMZÉSE'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('ÚTVONAL AI ELEMZÉSE'));
    await tester.pumpAndSettle();

    // A meghívható barátok a backendről töltődnek be.
    await tester.scrollUntilVisible(
      find.text('TÚRA MENTÉSE'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const Key('inviteFriend_f1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('inviteFriend_f1')));
    await tester.pumpAndSettle();

    expect(find.text('Kiválasztva: 1 barát, 0 csoport'), findsOneWidget);

    // Mentés (nem indítás): draft státusszal, a kiválasztott baráttal.
    await tester.ensureVisible(find.text('TÚRA MENTÉSE'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TÚRA MENTÉSE'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(backend.calls.contains('POST /api/tours'), isTrue);
    expect(backend.lastTourBody?['status'], 'draft');
    expect(
      backend.lastTourBody?['inviteUserIds'] as List<dynamic>,
      contains('f1'),
    );
    expect(find.textContaining('Túra elmentve'), findsOneWidget);

    // Mentés után a tervezőn maradunk (a túra nem indul el).
    expect(find.text('Tervezés'), findsOneWidget);
    expect(backend.tours, hasLength(1));
  });

  testWidgets('A Túráim fül a beérkező meghívásokat mutatja, elfogadás és '
      'elutasítás a backendre megy', (WidgetTester tester) async {
    final backend = _PlannerBackend();

    // Két meghívás: az egyiket elfogadjuk, a másikat elutasítjuk.
    backend.addTour(
      id: 'inv1',
      title: 'Szeged ➔ Tokaj',
      status: 'active',
      myRole: 'member',
      myStatus: 'invited',
      members: [
        _tourMember('leader-1', 'Kovács Ádám', role: 'leader'),
        _tourMember('me', 'Smoke Anna', status: 'invited', isSelf: true),
      ],
    );
    backend.addTour(
      id: 'inv2',
      title: 'Debrecen ➔ Hortobágy',
      status: 'planned',
      myRole: 'member',
      myStatus: 'invited',
      members: [
        _tourMember('leader-2', 'Nagy Béla', role: 'leader'),
        _tourMember('me', 'Smoke Anna', status: 'invited', isSelf: true),
      ],
    );

    await tester.pumpWidget(_buildApp(backend));
    await tester.pumpAndSettle();

    // A "Túráim" fülön a meghívások jelennek meg, saját túra még nincs.
    await tester.tap(find.text('Túráim'));
    await tester.pumpAndSettle();

    expect(find.text('Beérkező meghívások (2)'), findsOneWidget);
    expect(find.text('Saját túráim (1)'), findsNothing);
    expect(find.text('Meghívott: Kovács Ádám • 2 résztvevő'), findsOneWidget);

    // Elfogadás: a backendre megy, a túra a saját túrák közé kerül.
    await tester.tap(find.byKey(const Key('acceptInvite_inv1')));
    await tester.pumpAndSettle();

    expect(backend.calls.contains('PATCH /api/tours/inv1/members/me'), isTrue);
    expect(backend.lastInviteResponseBody?['status'], 'accepted');
    expect(find.text('Meghívás elfogadva: Szeged ➔ Tokaj'), findsOneWidget);
    expect(find.text('Beérkező meghívások (1)'), findsOneWidget);
    expect(find.text('Saját túráim (1)'), findsOneWidget);
    expect(find.text('Résztvevő'), findsOneWidget);
    expect(find.byKey(const Key('openTour_inv1')), findsOneWidget);
    expect(find.byKey(const Key('leaveTour_inv1')), findsOneWidget);

    // Elutasítás: a kártya elutasítottként marad, de még elfogadható.
    await tester.tap(find.byKey(const Key('declineInvite_inv2')));
    await tester.pumpAndSettle();

    expect(backend.calls.contains('PATCH /api/tours/inv2/members/me'), isTrue);
    expect(backend.lastInviteResponseBody?['status'], 'declined');
    expect(
      find.text('Meghívás elutasítva: Debrecen ➔ Hortobágy'),
      findsOneWidget,
    );
    expect(find.text('Elutasítva'), findsOneWidget);
    expect(find.byKey(const Key('declineInvite_inv2')), findsNothing);
    expect(find.byKey(const Key('acceptInvite_inv2')), findsOneWidget);
  });

  testWidgets('A mentett túra a Túráim fülről indítható és törölhető', (
    WidgetTester tester,
  ) async {
    final backend = _PlannerBackend();
    backend.addTour(
      id: 'd1',
      title: 'Budapest ➔ Balatonfüred',
      status: 'draft',
      members: [
        _tourMember('me', 'Smoke Anna', role: 'leader', isSelf: true),
        _tourMember('f1', 'Kovács Ádám', status: 'invited'),
      ],
    );

    await tester.pumpWidget(_buildApp(backend));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Túráim'));
    await tester.pumpAndSettle();

    // A mentett túra "Tervezet" státusszal, 1 meghívottal jelenik meg.
    expect(find.text('Saját túráim (1)'), findsOneWidget);
    expect(find.text('Tervezet'), findsOneWidget);
    expect(find.text('Vezető'), findsOneWidget);
    expect(find.text('1 résztvevő'), findsOneWidget);
    expect(find.text('1 meghívva'), findsOneWidget);

    // Indítás a listából: egyetlen PATCH a backendnek, active státuszra.
    await tester.tap(find.byKey(const Key('startTour_d1')));
    await tester.pumpAndSettle();

    expect(backend.lastTourPatchId, 'd1');
    expect(backend.lastTourPatchBody?['status'], 'active');
    expect(find.text('ÉRKEZÉS'), findsOneWidget);
    expect(find.text('Vezető: Smoke Anna • 1 résztvevő'), findsOneWidget);

    // A vezető befejezi a túrát, és visszatérünk a listához.
    await tester.tap(find.byTooltip('Túra befejezése'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('TÚRA BEFEJEZÉSE'));
    await tester.pumpAndSettle();

    expect(backend.lastTourPatchBody?['status'], 'finished');
    expect(find.text('Befejezett'), findsOneWidget);
    expect(find.byKey(const Key('startTour_d1')), findsNothing);

    // Törlés megerősítéssel: a túra eltűnik a listából.
    await tester.tap(find.byKey(const Key('deleteTour_d1')));
    await tester.pumpAndSettle();
    expect(find.text('Túra törlése'), findsOneWidget);

    await tester.tap(find.byKey(const Key('confirmDialogButton')));
    await tester.pumpAndSettle();

    expect(backend.calls.contains('DELETE /api/tours/d1'), isTrue);
    expect(find.text('Még nincs túrád'), findsOneWidget);
  });

  testWidgets('A résztvevő megnyitja az aktív túrát, majd kilép belőle', (
    WidgetTester tester,
  ) async {
    final backend = _PlannerBackend();
    backend.addTour(
      id: 'm1',
      title: 'Szeged ➔ Makó',
      status: 'active',
      myRole: 'member',
      myStatus: 'accepted',
      members: [
        _tourMember('leader-1', 'Kovács Ádám', role: 'leader'),
        _tourMember('me', 'Smoke Anna', isSelf: true),
      ],
    );

    await tester.pumpWidget(_buildApp(backend));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Túráim'));
    await tester.pumpAndSettle();

    expect(find.text('Aktív'), findsOneWidget);
    expect(find.text('Résztvevő'), findsOneWidget);

    // A résztvevő megnyitja a túrát: itt nincs "Túra befejezése", csak kilépés.
    await tester.tap(find.byKey(const Key('openTour_m1')));
    await tester.pumpAndSettle();

    expect(find.text('ÉRKEZÉS'), findsOneWidget);
    expect(find.text('Vezető: Kovács Ádám • 2 résztvevő'), findsOneWidget);
    expect(find.byTooltip('Túra befejezése'), findsNothing);
    expect(find.byTooltip('Kilépés a túra nézetből'), findsOneWidget);

    // Kilépés a nézetből: nem ír a backendre, csak visszatér a listához.
    await tester.tap(find.byTooltip('Kilépés a túra nézetből'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'A túra a vezetőnél tovább fut, a részvételed megmarad. '
        'Kilépsz a túra nézetéből?',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('KILÉPÉS A NÉZETBŐL'));
    await tester.pumpAndSettle();

    expect(find.text('Saját túráim (1)'), findsOneWidget);
    expect(backend.calls.where((call) => call.startsWith('PATCH')), isEmpty);

    // A résztvevő kilép a túrából: a tagsága törlődik a backendről.
    await tester.tap(find.byKey(const Key('leaveTour_m1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmDialogButton')));
    await tester.pumpAndSettle();

    expect(backend.calls.contains('DELETE /api/tours/m1/members/me'), isTrue);
    expect(find.text('Még nincs túrád'), findsOneWidget);
  });
}
