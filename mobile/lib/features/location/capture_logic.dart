import 'dart:io';

import 'package:image_picker/image_picker.dart';

import '../../core/location/geo.dart';
import '../../core/location/geocoding.dart';
import '../../core/location/location_fix.dart';
import '../../core/location/location_service.dart';
import '../../core/location/photo_metadata.dart';

/// The location stored with a photo, chosen at shutter time: the live fix if it is fresh,
/// otherwise one quick fresh fix. Never a stale last-known position, never an estimate.
Future<LocationFix?> fixAtShutter({
  required LocationFix? live,
  required LocationRules rules,
  required LocationService service,
  double? heading,
  Duration quickTimeout = const Duration(seconds: 6),
}) async {
  if (live != null && live.age() <= rules.maxFixAge) return live.withHeading(heading);
  try {
    return (await service.freshFix(timeout: quickTimeout, maxAge: rules.maxFixAge)).withHeading(heading);
  } on LocationFailure {
    return null;
  }
}

/// Address known for a point without making a new request when one nearby is cached.
GeocodeResult? cachedAddress(ReverseGeocodingService g, LocationFix? fix) =>
    fix != null && g is ReusingGeocoder ? g.nearby(fix.latitude, fix.longitude) : null;

/// One externally captured photo with what its own EXIF says.
class ImportCandidate {
  ImportCandidate(this.file, this.meta);
  final XFile file;
  final PhotoMetadata meta;

  /// Location record values for an EXIF import; null when the file has no GPS metadata.
  LocationFix? get fix => meta.hasLocation
      ? LocationFix(latitude: meta.latitude!, longitude: meta.longitude!, altitudeM: meta.altitudeM, headingDeg: meta.headingDeg, fixTime: meta.gpsTime ?? meta.capturedAt ?? DateTime.now(), fixTimeKnown: meta.gpsTime != null, source: 'EXIF')
      : null;
}

/// Reads EXIF from the original file (before compression strips it).
Future<ImportCandidate> readCandidate(XFile f, PhotoMetadataService meta) async {
  try {
    return ImportCandidate(f, await meta.read(await File(f.path).readAsBytes()));
  } catch (_) {
    return ImportCandidate(f, PhotoMetadata.empty);
  }
}
