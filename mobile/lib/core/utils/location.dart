import '../location/location_fix.dart';
import '../location/location_service.dart';

/// A fresh high-accuracy fix (never a stale last-known position). Throws a readable message.
Future<LocationFix> currentPosition() => const GeolocatorLocationService().freshFix();
