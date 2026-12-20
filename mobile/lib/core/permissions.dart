import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

/// Runtime permissions the field app needs. Background location is never requested.
enum AppPermission { location, camera, mediaLocation, notifications }

enum PermState { granted, approximate, denied, blocked, notApplicable }

extension PermStateX on PermState {
  bool get ok => this == PermState.granted || this == PermState.notApplicable;
}

/// Wrapper around the platform permission APIs (faked in tests).
abstract class AppPermissions {
  Future<PermState> status(AppPermission p);
  /// Shows the system dialog. Callers must request one permission at a time —
  /// Android can only show one dialog, a second concurrent request fails.
  Future<PermState> request(AppPermission p);
  Future<bool> locationServiceOn();
  Future<void> openAppSettings();
  Future<void> openLocationSettings();
}

class PlatformPermissions implements AppPermissions {
  const PlatformPermissions();

  ph.Permission? _perm(AppPermission p) => switch (p) {
        AppPermission.location => ph.Permission.locationWhenInUse,
        AppPermission.camera => ph.Permission.camera,
        AppPermission.mediaLocation => Platform.isAndroid ? ph.Permission.accessMediaLocation : null,
        AppPermission.notifications => ph.Permission.notification,
      };

  Future<PermState> _map(AppPermission p, ph.PermissionStatus s) async {
    if (s.isPermanentlyDenied || s.isRestricted) return PermState.blocked;
    if (!(s.isGranted || s.isLimited)) return PermState.denied;
    if (p == AppPermission.location) {
      try {
        if (await Geolocator.getLocationAccuracy() == LocationAccuracyStatus.reduced) return PermState.approximate;
      } catch (_) {}
    }
    return PermState.granted;
  }

  @override
  Future<PermState> status(AppPermission p) async {
    final perm = _perm(p);
    if (perm == null) return PermState.notApplicable;
    return _map(p, await perm.status);
  }

  @override
  Future<PermState> request(AppPermission p) async {
    final perm = _perm(p);
    if (perm == null) return PermState.notApplicable;
    return _map(p, await perm.request());
  }

  @override
  Future<bool> locationServiceOn() async {
    try {
      return await Geolocator.isLocationServiceEnabled();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> openAppSettings() => ph.openAppSettings();

  @override
  Future<void> openLocationSettings() async {
    await Geolocator.openLocationSettings();
  }
}

final appPermissionsProvider = Provider<AppPermissions>((ref) => const PlatformPermissions());

/// Set once the permissions screen has been shown in this app session.
class PermissionsPrompted extends Notifier<bool> {
  @override
  bool build() => false;
  void mark() => state = true;
}

final permissionsPromptedProvider = NotifierProvider<PermissionsPrompted, bool>(PermissionsPrompted.new);

/// Ensures the camera and then location permission sequentially (never concurrently).
Future<({PermState camera, PermState location})> ensureCameraAndLocation(AppPermissions p) async {
  var camera = await p.status(AppPermission.camera);
  if (camera == PermState.denied) camera = await p.request(AppPermission.camera);
  var location = await p.status(AppPermission.location);
  if (location == PermState.denied) location = await p.request(AppPermission.location);
  return (camera: camera, location: location);
}
