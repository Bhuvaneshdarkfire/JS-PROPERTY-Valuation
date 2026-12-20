import '../../core/catalog.dart';
import '../../core/db/local_store.dart' show UploadItem;
import '../../core/db/working_case.dart';
import '../../core/location/location_fix.dart';

/// One photograph as the engineer sees it: uploaded (server) or still queued.
class PhotoItem {
  PhotoItem.server(Map<String, dynamic> a)
      : key = a['id'] as String,
        serverId = a['id'] as String,
        upload = null,
        category = a['photoCategory'] as String?,
        subcategory = a['photoSubcategory'] as String?,
        floor = a['floor'] as String?,
        room = a['room'] as String?,
        caption = a['caption'] as String?,
        capturedAt = a['capturedAt'] as String?,
        createdAt = a['createdAt'] as String?,
        latitude = _d(a['latitude']),
        longitude = _d(a['longitude']),
        gpsAccuracy = _d(a['gpsAccuracy']),
        captureSource = a['captureSource'] as String?,
        sizeBytes = (a['sizeBytes'] as num?)?.toInt(),
        sortOrder = (a['sortOrder'] as num?)?.toInt() ?? 0,
        raw = a;

  PhotoItem.pending(UploadItem u)
      : key = 'local:${u.clientId}',
        serverId = null,
        upload = u,
        category = u.photoCategory,
        subcategory = u.photoSubcategory,
        floor = u.floor,
        room = u.room,
        caption = u.caption,
        capturedAt = u.capturedAt,
        createdAt = null,
        latitude = u.latitude,
        longitude = u.longitude,
        gpsAccuracy = u.gpsAccuracy,
        captureSource = u.captureSource,
        sizeBytes = null,
        sortOrder = u.sortOrder,
        raw = const {};

  final String key;
  final String? serverId;
  final UploadItem? upload;
  final String? category, subcategory, floor, room, caption, capturedAt, createdAt, captureSource;
  final double? latitude, longitude, gpsAccuracy;
  final int? sizeBytes;
  final int sortOrder;
  final Map<String, dynamic> raw;

  bool get isPending => upload != null;
  bool get classified => Catalog.current.category(category) != null;
  String get groupId => classified ? category! : unclassifiedId;
  String get description => Catalog.current.describe(category, subcategory, floor, room);

  /// The stored location record of an uploaded photo (same coordinates as the attachment).
  Map<String, dynamic>? get locationRecord {
    final l = raw['locations'];
    return l is List && l.isNotEmpty && l.first is Map ? Map<String, dynamic>.from(l.first as Map) : null;
  }

  String? get locationSource => upload?.locationSource ?? locationRecord?['source'] as String? ?? (latitude != null ? 'GPS' : null);
  double? get altitudeM => upload?.altitude ?? _d(locationRecord?['altitudeM']);
  double? get headingDeg => upload?.heading ?? _d(locationRecord?['headingDeg']);
  String? get locationAt => upload?.locationAt ?? locationRecord?['locationAt'] as String?;
  bool? get isMock => upload?.isMock ?? locationRecord?['isMock'] as bool?;
  Address? get address => isPending ? upload!.address : cleanAddress(locationRecord?['confirmedAddress']) ?? cleanAddress(locationRecord?['detectedAddress']);
  String? get addressState => isPending ? upload!.addressState : locationRecord?['addressState'] as String?;
  String? get geocodedAt => isPending ? upload!.geocodedAt : locationRecord?['geocodedAt'] as String?;
  /// True when the address was looked up well after the photo was taken.
  bool get addressLate {
    final g = DateTime.tryParse(geocodedAt ?? ''), t = DateTime.tryParse(capturedAt ?? '');
    return g != null && t != null && g.difference(t).inMinutes > 10;
  }

  static const unclassifiedId = 'UNCLASSIFIED';
  static double? _d(Object? v) => v == null ? null : double.tryParse(v.toString());
}

/// All photos of a case: uploaded first (in saved order), then queued ones.
List<PhotoItem> photoItems(WorkingCase c) => [
      for (final a in c.photos) PhotoItem.server(a),
      for (final u in c.uploads) if (u.isPhoto) PhotoItem.pending(u),
    ];

class CategoryStatus {
  const CategoryStatus(this.id, this.label, this.count, this.required);
  final String id, label;
  final int count, required;
  bool get missing => required > 0 && count < required;
  bool get complete => required > 0 && count >= required;
}

/// Per-category counts and requirements, in catalogue (report) order; the
/// Unclassified group is appended only when legacy photos exist.
List<CategoryStatus> categoryStatuses(List<PhotoItem> photos, Map<String, int> requirements) {
  final counts = <String, int>{};
  for (final p in photos) {
    counts[p.groupId] = (counts[p.groupId] ?? 0) + 1;
  }
  return [
    for (final c in Catalog.current.byReportOrder) CategoryStatus(c.id, c.label, counts[c.id] ?? 0, requirements[c.id] ?? 0),
    if ((counts[PhotoItem.unclassifiedId] ?? 0) > 0) CategoryStatus(PhotoItem.unclassifiedId, Catalog.current.unclassifiedLabel, counts[PhotoItem.unclassifiedId]!, 0),
  ];
}

class PhotoSummary {
  const PhotoSummary({required this.total, required this.pending, required this.categoriesCovered, required this.missing});
  final int total, pending, categoriesCovered;
  final List<CategoryStatus> missing;
}

PhotoSummary photoSummary(List<PhotoItem> photos, Map<String, int> requirements) {
  final s = categoryStatuses(photos, requirements);
  return PhotoSummary(
    total: photos.length,
    pending: photos.where((p) => p.isPending).length,
    categoriesCovered: s.where((x) => x.id != PhotoItem.unclassifiedId && x.count > 0).length,
    missing: s.where((x) => x.missing).toList(),
  );
}
