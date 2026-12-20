import 'dart:math' as math;

/// Coordinates are kept at 8 decimals (≈1 mm) — the same canonical value the server stores —
/// and shown at 7. Display precision is not GPS accuracy; accuracy is shown separately.
const coordDecimals = 8;
const displayDecimals = 7;

double canonicalCoord(double v) => double.parse(v.toStringAsFixed(coordDecimals));
String formatCoord(num? v, [int dp = displayDecimals]) => v == null ? '—' : v.toStringAsFixed(dp);
String formatLatLng(num? lat, num? lng) => lat == null || lng == null ? '—' : '${formatCoord(lat)}, ${formatCoord(lng)}';

bool validLat(num v) => v.isFinite && v >= -90 && v <= 90;
bool validLng(num v) => v.isFinite && v >= -180 && v <= 180;

/// Great-circle distance in metres (haversine, mean Earth radius).
double haversineM(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371008.8;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1), dLng = rad(lng2 - lng1);
  final a = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLng / 2), 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a)));
}

String? compassPoint(double? deg) {
  if (deg == null || !deg.isFinite) return null;
  const pts = ['N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', 'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW'];
  final d = ((deg % 360) + 360) % 360;
  return '${pts[(d / 22.5).round() % 16]} ${d.round()}°';
}

String formatDistance(double m) => m < 1000 ? '${m.toStringAsFixed(m < 10 ? 1 : 0)} m' : '${(m / 1000).toStringAsFixed(2)} km';

enum AccuracyGrade { excellent, good, moderate, poor, veryPoor, unknown }

extension AccuracyGradeLabel on AccuracyGrade {
  String get label => switch (this) {
        AccuracyGrade.excellent => 'Excellent',
        AccuracyGrade.good => 'Good',
        AccuracyGrade.moderate => 'Moderate',
        AccuracyGrade.poor => 'Poor',
        AccuracyGrade.veryPoor => 'Very poor',
        AccuracyGrade.unknown => 'No fix',
      };
}

enum Verification { nearby, review, mismatch, noReference }

extension VerificationLabel on Verification {
  String get label => switch (this) {
        Verification.nearby => 'Nearby',
        Verification.review => 'Review recommended',
        Verification.mismatch => 'Potential location mismatch',
        Verification.noReference => 'No assigned location',
      };
  String get api => switch (this) { Verification.nearby => 'NEARBY', Verification.review => 'REVIEW', Verification.mismatch => 'MISMATCH', Verification.noReference => 'NO_REFERENCE' };
}

/// Server-configurable rules (config/form-definitions → location). Defaults match the server.
class LocationRules {
  const LocationRules({this.bands = const [5, 10, 20, 50], this.maxFixAge = const Duration(seconds: 30), this.nearbyM = 20, this.reviewM = 50});
  final List<double> bands; // upper limits: excellent, good, moderate, poor
  final Duration maxFixAge;
  final double nearbyM, reviewM;

  factory LocationRules.fromJson(Map? j) {
    if (j == null) return const LocationRules();
    final b = (j['accuracyBands'] as List?)?.map((e) => ((e as Map)['maxM'] as num).toDouble()).toList();
    return LocationRules(
      bands: b != null && b.length == 4 ? b : const [5, 10, 20, 50],
      maxFixAge: Duration(seconds: (j['maxFixAgeSeconds'] as num?)?.toInt() ?? 30),
      nearbyM: (j['nearbyM'] as num?)?.toDouble() ?? 20,
      reviewM: (j['reviewM'] as num?)?.toDouble() ?? 50,
    );
  }

  AccuracyGrade grade(double? accuracyM) {
    if (accuracyM == null) return AccuracyGrade.unknown;
    if (accuracyM <= bands[0]) return AccuracyGrade.excellent;
    if (accuracyM <= bands[1]) return AccuracyGrade.good;
    if (accuracyM <= bands[2]) return AccuracyGrade.moderate;
    if (accuracyM <= bands[3]) return AccuracyGrade.poor;
    return AccuracyGrade.veryPoor;
  }

  /// Same rule as the server: benefit of the doubt for GPS uncertainty, but a poor fix is never "nearby".
  Verification classify(double? distanceM, double? accuracyM) {
    if (distanceM == null) return Verification.noReference;
    final acc = accuracyM != null && accuracyM > 0 ? accuracyM : 0.0;
    final best = math.max(0.0, distanceM - acc);
    if (best <= nearbyM) return acc > reviewM ? Verification.review : Verification.nearby;
    if (best <= reviewM) return Verification.review;
    return Verification.mismatch;
  }
}

/// LocationVerificationService: compares a point with the administrator-assigned property point.
class LocationVerificationService {
  const LocationVerificationService(this.rules);
  final LocationRules rules;

  ({double? distanceM, Verification result}) verify({required double lat, required double lng, double? accuracyM, double? assignedLat, double? assignedLng}) {
    final d = assignedLat == null || assignedLng == null ? null : haversineM(assignedLat, assignedLng, lat, lng);
    return (distanceM: d, result: rules.classify(d, accuracyM));
  }
}
