// Élő backend elleni füstteszt: a Flutter kliens API rétegét hívja meg.
// Lefedi a regisztrációt, a profilkezelést, a barátkéréseket, a csoportokat
// és a túrákat (létrehozás, státuszléptetés, meghívás, törlés).
//
// Futtatás (helyi backend):  dart run tool/api_smoke_test.dart
// Távoli backend ellen:      $env:API_BASE_URL='https://<backend-cim>/api'; dart run tool/api_smoke_test.dart
// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:math';

import 'package:moto_konvoj/services/api_client.dart';
import 'package:moto_konvoj/services/friends_service.dart';
import 'package:moto_konvoj/services/groups_service.dart';
import 'package:moto_konvoj/services/http_auth_api.dart';
import 'package:moto_konvoj/services/tours_service.dart';

Future<void> main() async {
  final String baseUrl =
      Platform.environment['API_BASE_URL'] ?? 'http://localhost:3000/api';
  print('backend: $baseUrl');

  final client = ApiClient(baseUrl: baseUrl);
  final api = HttpAuthApi(client);
  final friendsService = FriendsService(client);
  final groupsService = GroupsService(client);
  final toursService = ToursService(client);
  final suffix = Random().nextInt(99999);

  final session = await api.register(
    email: 'smoke$suffix@example.com',
    password: 'titkosJelszo123',
    displayName: 'Smoke Teszt',
    motorcycle: 'Honda CB500X',
  );
  print('register OK -> ${session.user.displayName} (${session.user.email})');

  api.setToken(session.token);

  final me = await api.fetchMe();
  print(
    'me OK -> ${me.displayName} / ${me.motorcycle} / initials=${me.initials}',
  );

  final updated = await api.updateProfile(
    displayName: 'Smoke Teszt Elek',
    motorcycle: 'Suzuki V-Strom 650',
  );
  print('patch OK -> ${updated.displayName} / ${updated.motorcycle}');

  // --- Barátok -------------------------------------------------------------
  final partnerSession = await api.register(
    email: 'smoke${suffix}b@example.com',
    password: 'titkosJelszo123',
    displayName: 'Smoke Partner',
  );
  final partner = partnerSession.user;
  print('partner register OK -> ${partner.displayName}');

  api.setToken(session.token);
  await friendsService.sendRequest(userId: partner.id);
  print('friend request OK -> ${partner.displayName}');

  api.setToken(partnerSession.token);
  final partnerRequests = await friendsService.fetchPendingRequests();
  final incoming = partnerRequests.firstWhere((request) => request.isIncoming);
  await friendsService.acceptRequest(incoming.id);
  print('accept OK -> kérés: ${incoming.id}');

  api.setToken(session.token);
  final friends = await friendsService.fetchFriends();
  print('friends OK -> ${friends.length} barát (${friends.first.displayName})');

  // --- Csoportok -----------------------------------------------------------
  final group = await groupsService.createGroup(
    name: 'Smoke Csapat $suffix',
    description: 'Füstteszt csoport',
  );
  print(
    'group create OK -> ${group.name} (${group.members.length} tag, '
    'tulajdonos=${group.isOwner})',
  );

  final withMember = await groupsService.addMember(
    group.id,
    userId: partner.id,
  );
  print('group add member OK -> ${withMember.memberCount} tag');

  // --- Túrák ---------------------------------------------------------------
  // A csoport meghívásával a partner is bekerül a túrába (invited állapotban).
  final tour = await toursService.createTour(
    title: 'Smoke túra $suffix',
    originName: 'Budapest',
    destinationName: 'Eger',
    status: 'planned',
    inviteGroupIds: <String>[group.id],
  );
  print(
    'tour create OK -> ${tour.title} (${tour.memberCount} résztvevő, '
    'vezető=${tour.isLeader})',
  );

  final tourList = await toursService.fetchTours();
  print('tours OK -> ${tourList.length} túra (${tourList.first.status})');

  final activeTour = await toursService.updateTour(tour.id, status: 'active');
  print('tour status OK -> ${activeTour.status}');

  try {
    await toursService.updateTour(tour.id, status: 'planned');
    print('HIBA: az aktív túra visszaállítása nem dobott kivételt');
  } on ApiException catch (error) {
    print('túra státusz hibakezelés OK -> HTTP ${error.statusCode}');
  }

  // Egy mentett tervezet (draft) egyből elindítható: a lépés átugorható.
  final draftTour = await toursService.createTour(
    title: 'Smoke tervezet $suffix',
    originName: 'Szeged',
    destinationName: 'Tokaj',
    status: 'draft',
  );
  final startedDraft = await toursService.updateTour(
    draftTour.id,
    status: 'active',
  );
  print('draft -> active OK -> ${startedDraft.status}');
  await toursService.deleteTour(draftTour.id);

  final renamed = await groupsService.updateGroup(
    group.id,
    name: '${group.name} Átnevezve',
    description: 'Módosított leírás',
  );
  print('group rename OK -> ${renamed.name} / ${renamed.description}');

  api.setToken(partnerSession.token);
  final partnerGroups = await groupsService.fetchGroups();
  final partnerView = partnerGroups.firstWhere((item) => item.id == group.id);
  print(
    'partner group view OK -> myRole=${partnerView.myRole}, '
    'saját tag=${partnerView.selfMember?.displayName}',
  );

  final partnerTours = await toursService.fetchTours();
  final partnerTour = partnerTours.firstWhere((item) => item.id == tour.id);
  print(
    'partner tour view OK -> myStatus=${partnerTour.myStatus}, '
    'vezető=${partnerTour.members.first.displayName}',
  );

  final acceptedTour = await toursService.respondToInvite(
    tour.id,
    accept: true,
  );
  print('invite accept OK -> myStatus=${acceptedTour.myStatus}');

  await groupsService.removeMember(group.id, partner.id);
  print('leave group OK -> ${partner.displayName} kilépett');

  api.setToken(session.token);
  await groupsService.deleteGroup(group.id);
  final afterDelete = await groupsService.fetchGroups();
  print('group delete OK -> maradék csoport: ${afterDelete.length}');

  await toursService.deleteTour(tour.id);
  print('tour delete OK -> ${tour.title}');

  try {
    await toursService.fetchTour(tour.id);
    print('HIBA: a törölt túra lekérése nem dobott kivételt');
  } on ApiException catch (error) {
    print('túra törlés hibakezelés OK -> HTTP ${error.statusCode}');
  }

  // --- Hibakezelés ---------------------------------------------------------
  try {
    await api.login(email: 'smoke$suffix@example.com', password: 'rosszJelszo');
    print('HIBA: a hibás jelszó nem dobott kivételt');
  } on ApiException catch (error) {
    print('hibakezelés OK -> HTTP ${error.statusCode}: ${error.message}');
  }

  await friendsService.removeFriend(partner.id);
  print('friend remove OK -> ${partner.displayName}');

  try {
    await friendsService.removeFriend(partner.id);
    print('HIBA: a barát törlése nem dobott kivételt');
  } on ApiException catch (error) {
    print('barát törlés hibakezelés OK -> HTTP ${error.statusCode}');
  }

  client.close();
  print('SMOKE TEST PASSED');
}
