import '../models/member_position.dart';
import 'api_client.dart';

/// A túra résztvevőinek pozíciói (`/api/tours/:id/positions`).
///
/// A saját pozíciót REST-en keresztül küldjük fel; a szerver azonnal kiküldi
/// a többi résztvevőnek Socket.io-n (`position:update`).
class PositionsService {
  PositionsService(this._client);

  final ApiClient _client;

  /// A túra résztvevőinek legutóbbi ismert pozíciói.
  Future<List<MemberPosition>> fetchPositions(String tourId) async {
    final data = await _client.get('/tours/$tourId/positions');
    final items = data['positions'] as List<dynamic>? ?? const <dynamic>[];

    return items
        .map((item) => MemberPosition.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  /// A saját pozíció elküldése a túrára.
  Future<void> sendPosition(
    String tourId, {
    required double lat,
    required double lng,
    double? speedMps,
    double? heading,
  }) async {
    await _client.post(
      '/tours/$tourId/positions',
      body: <String, dynamic>{
        'lat': lat,
        'lng': lng,
        if (speedMps != null && speedMps >= 0) 'speedMps': speedMps,
        if (heading != null && heading >= 0 && heading <= 360)
          'heading': heading,
      },
    );
  }
}
