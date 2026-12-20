import 'dart:typed_data';

import 'package:exif/exif.dart';

import 'geo.dart';

/// Metadata read from a photo's own EXIF. Nothing is filled in from the phone.
class PhotoMetadata {
  const PhotoMetadata({this.latitude, this.longitude, this.altitudeM, this.gpsTime, this.capturedAt, this.cameraModel, this.orientation, this.headingDeg});
  final double? latitude, longitude, altitudeM, headingDeg;
  final DateTime? gpsTime, capturedAt;
  final String? cameraModel;
  final int? orientation;
  bool get hasLocation => latitude != null && longitude != null;
  static const empty = PhotoMetadata();
}

/// PhotoMetadataService: EXIF reader for imported (external GPS camera) photos.
abstract class PhotoMetadataService {
  Future<PhotoMetadata> read(Uint8List bytes);
}

class ExifPhotoMetadataService implements PhotoMetadataService {
  const ExifPhotoMetadataService();

  @override
  Future<PhotoMetadata> read(Uint8List bytes) async {
    final Map<String, IfdTag> t;
    try {
      t = await readExifFromBytes(bytes);
    } catch (_) {
      return PhotoMetadata.empty;
    }
    return parse(t);
  }

  static double? _ratio(Object? v) {
    if (v is Ratio) return v.denominator == 0 ? null : v.toDouble();
    if (v is num) return v.toDouble();
    return null;
  }

  static double? _dms(IfdTag? tag, IfdTag? ref) {
    if (tag == null) return null;
    final parts = tag.values.toList().map(_ratio).toList();
    if (parts.length < 3 || parts.any((p) => p == null)) return null;
    var v = parts[0]! + parts[1]! / 60 + parts[2]! / 3600;
    final r = ref?.printable.trim().toUpperCase() ?? '';
    if (r.startsWith('S') || r.startsWith('W')) v = -v;
    return v;
  }

  static DateTime? _exifDate(String? s) {
    if (s == null) return null;
    final m = RegExp(r'^(\d{4}):(\d{2}):(\d{2})[ T](\d{2}):(\d{2}):(\d{2})').firstMatch(s.trim());
    if (m == null) return null;
    final p = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
    if (p[0] < 1990) return null;
    return DateTime(p[0], p[1], p[2], p[3], p[4], p[5]);
  }

  static PhotoMetadata parse(Map<String, IfdTag> t) {
    var lat = _dms(t['GPS GPSLatitude'], t['GPS GPSLatitudeRef']);
    var lng = _dms(t['GPS GPSLongitude'], t['GPS GPSLongitudeRef']);
    // Reject impossible or "null island" values rather than pass them on.
    if (lat == null || lng == null || !validLat(lat) || !validLng(lng) || (lat == 0 && lng == 0)) lat = lng = null;
    double? alt = t['GPS GPSAltitude'] == null ? null : _ratio(t['GPS GPSAltitude']!.values.toList().firstOrNull);
    if (alt != null && t['GPS GPSAltitudeRef']?.values.toList().firstOrNull == 1) alt = -alt;
    DateTime? gpsTime;
    final ds = t['GPS GPSDate']?.printable ?? t['GPS GPSDateStamp']?.printable;
    final ts = t['GPS GPSTimeStamp']?.values.toList().map(_ratio).toList();
    if (ds != null && ts != null && ts.length == 3 && ts.every((e) => e != null)) {
      final d = RegExp(r'(\d{4}):(\d{2}):(\d{2})').firstMatch(ds);
      if (d != null) gpsTime = DateTime.utc(int.parse(d.group(1)!), int.parse(d.group(2)!), int.parse(d.group(3)!), ts[0]!.toInt(), ts[1]!.toInt(), ts[2]!.toInt());
    }
    // DateTimeOriginal is local camera time; apply OffsetTimeOriginal when present.
    var taken = _exifDate(t['EXIF DateTimeOriginal']?.printable ?? t['Image DateTime']?.printable);
    final off = RegExp(r'^([+-])(\d{2}):(\d{2})$').firstMatch(t['EXIF OffsetTimeOriginal']?.printable.trim() ?? '');
    if (taken != null && off != null) {
      final mins = (int.parse(off.group(2)!) * 60 + int.parse(off.group(3)!)) * (off.group(1) == '-' ? -1 : 1);
      taken = DateTime.utc(taken.year, taken.month, taken.day, taken.hour, taken.minute, taken.second).subtract(Duration(minutes: mins));
    }
    final model = [t['Image Make']?.printable.trim(), t['Image Model']?.printable.trim()].where((s) => s != null && s.isNotEmpty).join(' ');
    final dir = t['GPS GPSImgDirection'] == null ? null : _ratio(t['GPS GPSImgDirection']!.values.toList().firstOrNull);
    return PhotoMetadata(
      latitude: lat == null ? null : canonicalCoord(lat),
      longitude: lng == null ? null : canonicalCoord(lng),
      altitudeM: alt,
      gpsTime: gpsTime,
      capturedAt: taken ?? gpsTime,
      cameraModel: model.isEmpty ? null : model,
      orientation: t['Image Orientation']?.values.toList().firstOrNull as int?,
      headingDeg: dir != null && dir >= 0 && dir <= 360 ? dir : null,
    );
  }
}
