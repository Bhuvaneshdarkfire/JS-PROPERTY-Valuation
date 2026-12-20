import 'local_store.dart';

/// A case as the engineer sees it: the last server snapshot overlaid with
/// local (unsynced) edits and queued uploads. Pure data, built by [mergeCase].
class WorkingCase {
  WorkingCase({
    required this.snapshot,
    required this.property,
    required this.inspection,
    required this.valuation,
    required this.measurements,
    required this.drawings,
    required this.attachments,
    required this.uploads,
    required this.records,
    this.locations = const [],
  });

  /// Property-level location records (confirmed / corrected / OCR): server copies plus unsynced local ones.
  final List<Map<String, dynamic>> locations;

  /// Administrator-provided property point (server value only).
  double? get assignedLat => double.tryParse('${(snapshot['property'] as Map?)?['latitude'] ?? ''}');
  double? get assignedLng => double.tryParse('${(snapshot['property'] as Map?)?['longitude'] ?? ''}');
  String? get assignedAddress {
    final p = snapshot['property'] as Map? ?? const {};
    final s = [p['addressLine1'], p['addressLine2'], p['locality'], p['city'], p['district'], p['state'], p['pincode']].whereType<String>().where((e) => e.isNotEmpty).join(', ');
    return s.isEmpty ? null : s;
  }

  /// The location representing the property: newest manual correction, else newest confirmation.
  Map<String, dynamic>? get propertyLocation {
    Map<String, dynamic>? pick(String t) => locations.where((l) => l['type'] == t).lastOrNull;
    return pick('MANUAL_CORRECTION') ?? pick('ENGINEER_CONFIRMED');
  }

  final Map<String, dynamic> snapshot;
  final Map<String, dynamic> property;
  final Map<String, dynamic> inspection;
  final Map<String, dynamic> valuation;
  final List<Map<String, dynamic>> measurements;
  final List<Map<String, dynamic>> drawings;
  final List<Map<String, dynamic>> attachments;
  final List<UploadItem> uploads;
  final List<LocalRecord> records;

  String get id => snapshot['id'] as String;
  String get status => snapshot['status'] as String;
  String get referenceNo => snapshot['referenceNo'] as String;
  String get title => snapshot['title'] as String? ?? '';
  List<String> get availableActions => List<String>.from(snapshot['availableActions'] as List? ?? const []);

  /// Engineers may edit only while assigned / in progress / correction required.
  bool get editable => const ['ASSIGNED', 'IN_PROGRESS', 'CORRECTION_REQUIRED'].contains(status);

  int serverVersion(Entity e) => switch (e) {
        Entity.property => (snapshot['property'] as Map?)?['version'] as int? ?? 0,
        Entity.inspection => (snapshot['inspection'] as Map?)?['version'] as int? ?? 0,
        Entity.valuation => (snapshot['valuation'] as Map?)?['version'] as int? ?? 0,
        _ => 0,
      };

  int get pendingCount => records.where((r) => r.state == SyncState.pending).length + uploads.where((u) => u.state == 'pending' || u.state == 'uploading').length;
  int get failedCount => records.where((r) => r.state == SyncState.failed).length + uploads.where((u) => u.state == 'failed').length;
  int get conflictCount => records.where((r) => r.state == SyncState.conflict).length;
  bool get hasUnsynced => pendingCount + failedCount + conflictCount > 0;

  List<Map<String, dynamic>> get photos => attachments.where((a) => (a['category'] as String).endsWith('_PHOTO')).toList();
  /// Finance company details (null for legacy cases).
  Map<String, dynamic>? get financeCompany => snapshot['financeCompany'] is Map ? Map<String, dynamic>.from(snapshot['financeCompany']) : null;
  String get financeCompanyName => (financeCompany?['displayName'] ?? financeCompany?['name']) as String? ?? 'Unassigned Finance Company';
  String? get applicantName => snapshot['applicantName'] as String?;

  /// Admin-defined case type (null for cases created before case types existed).
  CaseTypeInfo? get caseType => snapshot['caseType'] is Map ? CaseTypeInfo.fromJson(Map<String, dynamic>.from(snapshot['caseType'])) : null;

  /// Admin-configured minimum photos per category for this case (empty = only the base rule).
  Map<String, int> get photoRequirements => {
        for (final r in (snapshot['photoRequirements'] as List? ?? const []))
          if (r is Map) r['categoryId'] as String: (r['minCount'] as num).toInt(),
      };
  List<Map<String, dynamic>> get documents => attachments.where((a) => a['category'] == 'DOCUMENT').toList();
}

Map<String, dynamic> _map(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

WorkingCase mergeCase(Map<String, dynamic> snapshot, List<LocalRecord> records, List<UploadItem> uploads, [List<LocalLocation> localLocations = const []]) {
  final serverLocs = [for (final l in (snapshot['locations'] as List? ?? const [])) _map(l)];
  final serverClientIds = {for (final l in serverLocs) l['clientId']};
  Map<String, dynamic> single(Entity e, String key) {
    final base = _map(snapshot[key]);
    final rec = records.where((r) => r.entity == e).firstOrNull;
    if (rec == null) return base;
    return {...base, ...rec.data, '_localId': rec.localId, '_state': rec.state.name};
  }

  List<Map<String, dynamic>> items(Entity e, String key) {
    final server = [for (final x in (snapshot[key] as List? ?? const [])) _map(x)];
    final recs = records.where((r) => r.entity == e).toList();
    final byServerId = {for (final r in recs) if (r.serverId != null) r.serverId!: r};
    final out = <Map<String, dynamic>>[];
    for (final s in server) {
      final r = byServerId.remove(s['id']);
      if (r == null) {
        out.add({...s, '_localId': s['id'], '_state': 'synced'});
      } else if (!r.deleted) {
        out.add({...s, ...r.data, '_localId': r.localId, '_state': r.state.name});
      }
    }
    // Local creations, and synced items the snapshot does not include yet.
    for (final r in recs) {
      if (r.deleted) continue;
      if (r.serverId == null || byServerId.containsKey(r.serverId)) {
        out.add({...r.data, 'id': r.serverId, '_localId': r.localId, '_state': r.state.name});
      }
    }
    return out;
  }

  return WorkingCase(
    snapshot: snapshot,
    property: single(Entity.property, 'property'),
    inspection: single(Entity.inspection, 'inspection'),
    valuation: single(Entity.valuation, 'valuation'),
    measurements: items(Entity.measurement, 'measurements'),
    drawings: items(Entity.drawing, 'drawings'),
    attachments: [for (final a in (snapshot['attachments'] as List? ?? const [])) _map(a)],
    uploads: uploads.where((u) => u.state != 'done' || !(snapshot['attachments'] as List? ?? const []).any((a) => a['id'] == u.serverId)).toList(),
    records: records,
    locations: [
      ...serverLocs,
      for (final l in localLocations)
        if (!serverClientIds.contains(l.clientId)) l.toRecordJson(),
    ]..sort((a, b) => '${a['capturedAt'] ?? a['createdAt']}'.compareTo('${b['capturedAt'] ?? b['createdAt']}')),
  );
}

/// Case type as sent by the server: name, badge colour and optional construction stages.
class CaseTypeInfo {
  const CaseTypeInfo({required this.id, required this.name, required this.code, required this.colorHex, this.stages = const [], this.requireStage = false});
  factory CaseTypeInfo.fromJson(Map<String, dynamic> j) => CaseTypeInfo(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? 'Case',
        code: j['code'] as String? ?? '',
        colorHex: j['color'] as String? ?? '#2563EB',
        stages: [for (final s in (j['stages'] as List? ?? const [])) s.toString()],
        requireStage: j['requireStage'] == true,
      );
  final String id, name, code, colorHex;
  final List<String> stages;
  final bool requireStage;

  bool get tracksStages => stages.isNotEmpty;

  /// Parsed badge colour; falls back to the brand blue for malformed values.
  int get colorValue {
    final h = colorHex.replaceFirst('#', '');
    final v = h.length == 6 ? int.tryParse(h, radix: 16) : null;
    return 0xFF000000 | (v ?? 0x2563EB);
  }
}

