import 'dart:convert';

import 'geo.dart';

/// Address fields (same keys as the server). Only what a provider returned is present.
typedef Address = Map<String, String>;

const addressKeys = [
  'buildingName', 'doorNumber', 'street', 'road', 'locality', 'neighbourhood', 'village', 'town', 'city',
  'subdistrict', 'district', 'state', 'postcode', 'country', 'formatted',
];
const addressLabels = {
  'buildingName': 'Building', 'doorNumber': 'Door no.', 'street': 'Street', 'road': 'Road', 'locality': 'Locality',
  'neighbourhood': 'Neighbourhood', 'village': 'Village', 'town': 'Town', 'city': 'City', 'subdistrict': 'Taluk / subdistrict',
  'district': 'District', 'state': 'State', 'postcode': 'PIN code', 'country': 'Country', 'formatted': 'Full address',
};

Address? cleanAddress(Object? input) {
  if (input is String) {
    try {
      input = jsonDecode(input);
    } catch (_) {
      return null;
    }
  }
  if (input is! Map) return null;
  final out = <String, String>{};
  for (final k in addressKeys) {
    final v = input[k];
    if (v is String && v.trim().isNotEmpty) out[k] = v.trim();
  }
  return out.isEmpty ? null : out;
}

List<String> _dedupe(List<String?> parts) {
  final seen = <String>{};
  return [
    for (final p in parts)
      if (p != null && p.trim().isNotEmpty && seen.add(p.trim().toLowerCase())) p.trim(),
  ];
}

/// One readable Indian-style address line (mirrors the server's addressLine):
/// "12, Anna Salai, Teynampet, Chennai, Tamil Nadu 600018, India". Raw provider text is a fallback.
String? addressLine(Address? a) {
  if (a == null) return null;
  final street = [a['doorNumber'], a['street'] ?? a['road']].whereType<String>().where((e) => e.isNotEmpty).join(', ');
  final city = a['city'] ?? a['town'] ?? a['village'];
  final stateLine = [a['state'], a['postcode']].whereType<String>().where((e) => e.isNotEmpty).join(' ');
  final parts = _dedupe([a['buildingName'], street, a['locality'] ?? a['neighbourhood'], city, a['district'] != city ? a['district'] : null, stateLine, a['country']]);
  if (parts.length >= 2) return parts.join(', ');
  final raw = a['formatted']?.trim();
  return (raw != null && raw.isNotEmpty) ? raw : parts.firstOrNull;
}

/// Short place headline like a GPS map camera: "Chennai, Tamil Nadu, India".
String? placeTitle(Address? a) {
  if (a == null) return null;
  final parts = _dedupe([a['city'] ?? a['town'] ?? a['village'] ?? a['subdistrict'] ?? a['district'], a['state'], a['country']]);
  return parts.isEmpty ? null : parts.join(', ');
}

/// Address state labels (server enum AddressState).
const addressStateLabels = {
  'DETECTED': 'Automatically detected',
  'CONFIRMED': 'Engineer confirmed',
  'CORRECTED': 'Manually corrected',
  'PENDING': 'Pending address lookup',
  'UNAVAILABLE': 'Address unavailable',
};

/// One GPS fix exactly as the device reported it. Coordinates are canonicalised once, here,
/// and that value is what gets stored, stamped, mapped, uploaded and reported.
class LocationFix {
  LocationFix({
    required double latitude,
    required double longitude,
    this.accuracyM,
    this.altitudeM,
    this.headingDeg,
    required this.fixTime,
    this.source = 'GPS',
    this.isMock,
    this.precise = true,
    this.fixTimeKnown = true,
  })  : latitude = canonicalCoord(latitude),
        longitude = canonicalCoord(longitude);

  final double latitude, longitude;
  final double? accuracyM, altitudeM, headingDeg;
  final DateTime fixTime;
  final String source; // GPS | NETWORK | FUSED | EXIF | OCR | MAP
  final bool? isMock;
  /// False when the user granted only approximate location.
  final bool precise;
  /// False for imported photos whose EXIF has no GPS time (location_at is then not sent).
  final bool fixTimeKnown;

  Duration age([DateTime? now]) => (now ?? DateTime.now()).difference(fixTime);

  LocationFix withHeading(double? h) => LocationFix(latitude: latitude, longitude: longitude, accuracyM: accuracyM, altitudeM: altitudeM, headingDeg: h ?? headingDeg, fixTime: fixTime, source: source, isMock: isMock, precise: precise, fixTimeKnown: fixTimeKnown);

  Map<String, Object?> toRow() => {
        'latitude': latitude, 'longitude': longitude, 'gps_accuracy': accuracyM, 'altitude': altitudeM, 'heading': headingDeg,
        'location_at': fixTimeKnown ? fixTime.toUtc().toIso8601String() : null, 'location_source': source, 'is_mock': isMock == null ? null : (isMock! ? 1 : 0),
      };

  Map<String, dynamic> toApi() => {
        'latitude': latitude, 'longitude': longitude, 'accuracyM': ?accuracyM, 'altitudeM': ?altitudeM, 'headingDeg': ?headingDeg,
        if (fixTimeKnown) 'locationAt': fixTime.toUtc().toIso8601String(), 'locationSource': source, 'isMock': ?isMock,
      };
}
