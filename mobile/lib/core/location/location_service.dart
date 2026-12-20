import 'dart:async';
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'location_fix.dart';

enum LocationAccess { precise, approximate, servicesOff, denied, deniedForever }

enum LocationFailureKind { servicesOff, denied, deniedForever, timeout, stale, unavailable }

class LocationFailure implements Exception {
  const LocationFailure(this.kind, this.message);
  final LocationFailureKind kind;
  final String message;
  @override
  String toString() => message;
}

/// LocationService: fresh, high-accuracy fixes only. Never falls back to stale last-known
/// coordinates and never estimates a missing position.
abstract class LocationService {
  Future<LocationAccess> access({bool request = true});
  /// A new fix no older than [maxAge]; throws [LocationFailure] otherwise.
  Future<LocationFix> freshFix({Duration timeout = const Duration(seconds: 25), Duration maxAge = const Duration(seconds: 30)});
  /// Live updates (foreground only) for the accuracy indicator and the camera overlay.
  Stream<LocationFix> watch();
  Future<void> openSettings();
}

class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService();

  @override
  Future<LocationAccess> access({bool request = true}) async {
    if (!await Geolocator.isLocationServiceEnabled()) return LocationAccess.servicesOff;
    var perm = await Geolocator.checkPermission();
    // "While using the app" only — background location is never requested.
    if (perm == LocationPermission.denied && request) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.deniedForever) return LocationAccess.deniedForever;
    if (perm == LocationPermission.denied || perm == LocationPermission.unableToDetermine) return LocationAccess.denied;
    try {
      return await Geolocator.getLocationAccuracy() == LocationAccuracyStatus.reduced ? LocationAccess.approximate : LocationAccess.precise;
    } catch (_) {
      return LocationAccess.precise; // platforms without the distinction
    }
  }

  LocationSettings get _settings => AndroidSettings(accuracy: LocationAccuracy.best, distanceFilter: 0, intervalDuration: const Duration(seconds: 1));

  LocationFix _fix(Position p, bool precise) => LocationFix(
        latitude: p.latitude,
        longitude: p.longitude,
        accuracyM: p.accuracy > 0 ? p.accuracy : null,
        altitudeM: p.altitude != 0 || p.altitudeAccuracy > 0 ? p.altitude : null,
        headingDeg: p.heading > 0 && p.headingAccuracy > 0 && p.speed > 0.5 ? p.heading : null, // course is only meaningful while moving
        fixTime: p.timestamp.toLocal(),
        source: 'GPS',
        isMock: p.isMocked,
        precise: precise,
      );

  Future<bool> _ensure() async {
    final a = await access();
    switch (a) {
      case LocationAccess.servicesOff:
        throw const LocationFailure(LocationFailureKind.servicesOff, 'Location (GPS) is turned off. Turn it on to record coordinates.');
      case LocationAccess.denied:
        throw const LocationFailure(LocationFailureKind.denied, 'Location permission was denied.');
      case LocationAccess.deniedForever:
        throw const LocationFailure(LocationFailureKind.deniedForever, 'Location permission is blocked. Allow precise location in Settings.');
      case LocationAccess.approximate:
        return false;
      case LocationAccess.precise:
        return true;
    }
  }

  @override
  Future<LocationFix> freshFix({Duration timeout = const Duration(seconds: 25), Duration maxAge = const Duration(seconds: 30)}) async {
    final precise = await _ensure();
    final Position p;
    try {
      p = await Geolocator.getCurrentPosition(locationSettings: AndroidSettings(accuracy: LocationAccuracy.best, timeLimit: timeout));
    } on TimeoutException {
      throw const LocationFailure(LocationFailureKind.timeout, 'No GPS fix yet. Move to an open area and try again.');
    } catch (e) {
      throw LocationFailure(LocationFailureKind.unavailable, 'Location unavailable: $e');
    }
    final fix = _fix(p, precise);
    if (fix.age() > maxAge) throw LocationFailure(LocationFailureKind.stale, 'The device returned an old location (${fix.age().inSeconds}s). Try again.');
    return fix;
  }

  @override
  Stream<LocationFix> watch() async* {
    final precise = await _ensure();
    yield* Geolocator.getPositionStream(locationSettings: _settings).map((p) => _fix(p, precise));
  }

  @override
  Future<void> openSettings() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }
}

/// Tilt-compensated magnetic compass from the accelerometer and magnetometer.
/// Emits nothing on devices without a magnetometer.
class CompassService {
  CompassService({Stream<List<double>>? accel, Stream<List<double>>? magnet})
      : _accel = accel ?? accelerometerEventStream().map((e) => [e.x, e.y, e.z]),
        _magnet = magnet ?? magnetometerEventStream().map((e) => [e.x, e.y, e.z]);
  final Stream<List<double>> _accel, _magnet;

  Stream<double> heading() {
    late StreamController<double> ctl;
    StreamSubscription? a, m;
    List<double>? g;
    double? smooth;
    ctl = StreamController<double>(
      onListen: () {
        a = _accel.listen((v) => g = v, onError: (_) {});
        m = _magnet.listen((e) {
          if (g == null) return;
          final h = headingFrom(g!, e);
          if (h == null) return;
          // Low-pass across the 0/360 boundary.
          if (smooth == null) {
            smooth = h;
          } else {
            var d = h - smooth!;
            if (d > 180) d -= 360;
            if (d < -180) d += 360;
            smooth = (smooth! + d * 0.15 + 360) % 360;
          }
          ctl.add(smooth!);
        }, onError: (_) {});
      },
      onCancel: () async {
        await a?.cancel();
        await m?.cancel();
      },
    );
    return ctl.stream;
  }

  /// Azimuth in degrees from gravity [g] and geomagnetic [e] vectors (Android getRotationMatrix/getOrientation).
  static double? headingFrom(List<double> g, List<double> e) {
    final ax = g[0], ay = g[1], az = g[2];
    var hx = e[1] * az - e[2] * ay, hy = e[2] * ax - e[0] * az, hz = e[0] * ay - e[1] * ax;
    final normH = math.sqrt(hx * hx + hy * hy + hz * hz);
    if (normH < 0.1) return null; // free fall or no field
    hx /= normH;
    hy /= normH;
    hz /= normH;
    final normA = math.sqrt(ax * ax + ay * ay + az * az);
    final nx = ax / normA, nz = az / normA;
    final my = nz * hx - nx * hz;
    final az0 = math.atan2(hy, my);
    return (az0 * 180 / math.pi + 360) % 360;
  }
}
