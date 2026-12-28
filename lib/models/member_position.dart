import 'package:latlong2/latlong.dart';

/// Egy résztvevő legutóbbi ismert pozíciója a túrán.
///
/// A backend `GET /api/tours/:id/positions` válaszából, illetve a Socket.io
/// `position:update` eseményéből érkezik.
class MemberPosition {
  const MemberPosition({
    required this.userId,
    required this.lat,
    required this.lng,
    this.displayName,
    this.speedMps,
    this.heading,
    this.recordedAt,
  });

  factory MemberPosition.fromJson(Map<String, dynamic> json) {
    return MemberPosition(
      userId: json['userId'] as String? ?? '',
      displayName: json['displayName'] as String?,
      lat: (json['lat'] as num?)?.toDouble() ?? 0,
      lng: (json['lng'] as num?)?.toDouble() ?? 0,
      speedMps: (json['speedMps'] as num?)?.toDouble(),
      heading: (json['heading'] as num?)?.toDouble(),
      recordedAt: DateTime.tryParse(json['recordedAt'] as String? ?? ''),
    );
  }

  final String userId;
  final String? displayName;
  final double lat;
  final double lng;

  /// Haladási sebesség méter/másodpercben (ha ismert).
  final double? speedMps;

  /// Haladási irány fokban (0 = észak), ha ismert.
  final double? heading;

  /// Mikor rögzítette a pozíciót a kliens.
  final DateTime? recordedAt;

  /// A pozíció koordinátája a térképen.
  LatLng get point => LatLng(lat, lng);
}
