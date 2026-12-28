import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../models/member_position.dart';

/// Valós idejű kapcsolat egy túrához (Socket.io).
///
/// A szerver a túra szobájába küldi a friss pozíciókat (`position:update`),
/// így a résztvevők mozgása azonnal megjelenik a térképen. A kapcsolat a
/// bejelentkezési JWT tokennel hitelesített (`handshake.auth.token`).
class TourRealtime {
  TourRealtime({required String apiBaseUrl, required this.token})
    : _socketUrl = socketUrlFrom(apiBaseUrl);

  final String _socketUrl;

  /// A Socket.io kézfogásban küldött JWT token.
  final String token;

  io.Socket? _socket;
  final StreamController<MemberPosition> _positions =
      StreamController<MemberPosition>.broadcast();

  /// A túra résztvevőinek friss pozíciói.
  Stream<MemberPosition> get positions => _positions.stream;

  /// Kapcsolódás és belépés a túra szobájába.
  void connect(String tourId) {
    disconnect();

    final io.Socket socket = io.io(
      _socketUrl,
      io.OptionBuilder()
          .setTransports(<String>['websocket'])
          .setAuth(<String, dynamic>{'token': token})
          .enableForceNew()
          .disableAutoConnect()
          .build(),
    );

    socket.onConnect((_) {
      socket.emit('tour:join', <String, dynamic>{'tourId': tourId});
    });

    socket.on('position:update', (dynamic data) {
      if (data is! Map) {
        return;
      }

      final dynamic position = data['position'];

      if (position is! Map) {
        return;
      }

      _positions.add(
        MemberPosition.fromJson(Map<String, dynamic>.from(position)),
      );
    });

    _socket = socket;
    socket.connect();
  }

  /// Kilépés a túra szobájából és a kapcsolat bontása.
  void disconnect() {
    final io.Socket? socket = _socket;
    _socket = null;

    if (socket != null) {
      socket.off('position:update');
      socket.disconnect();
      socket.dispose();
    }
  }

  /// A kapcsolat és a streamek végleges lezárása.
  void dispose() {
    disconnect();
    _positions.close();
  }

  /// `http://host:3000/api` -> `http://host:3000` (a Socket.io a gyökérporton fut).
  static String socketUrlFrom(String apiBaseUrl) {
    return apiBaseUrl.replaceFirst(RegExp(r'/api/?$'), '');
  }
}
