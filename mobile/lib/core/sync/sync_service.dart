import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../db/local_store.dart';
import '../location/geocoding.dart';

class SyncReport {
  int applied = 0, conflicts = 0, failed = 0, uploaded = 0, uploadFailed = 0;
  bool pulled = false;
  String? error;

  bool get ok => error == null && conflicts == 0 && failed == 0 && uploadFailed == 0;

  String summary() {
    if (error != null) return error!;
    final parts = <String>[
      if (applied > 0) '$applied change${applied == 1 ? '' : 's'} sent',
      if (uploaded > 0) '$uploaded file${uploaded == 1 ? '' : 's'} uploaded',
      if (conflicts > 0) '$conflicts conflict${conflicts == 1 ? '' : 's'} need attention',
      if (failed + uploadFailed > 0) '${failed + uploadFailed} failed',
    ];
    return parts.isEmpty ? 'Everything is up to date' : parts.join(' · ');
  }
}

/// Push queued edits → upload files → pull fresh snapshots. Manual / on reconnect
/// (advanced background sync is out of MVP scope).
class SyncService {
  SyncService(this.api, this.store, {ReverseGeocodingService? geocoder}) : geocoder = geocoder ?? ReusingGeocoder(ServerReverseGeocoder(api));
  final ApiClient api;
  final LocalStore store;
  final ReverseGeocodingService geocoder;
  bool _running = false;

  Future<SyncReport> syncAll({void Function(String stage)? onStage, void Function(String clientId, double p)? onUploadProgress}) async {
    final report = SyncReport();
    if (_running) return report..error = 'Sync already in progress';
    _running = true;
    try {
      onStage?.call('Sending changes');
      await push(report);
      await pushLocations(report);
      onStage?.call('Uploading files');
      await uploadAll(report, onProgress: onUploadProgress);
      onStage?.call('Downloading cases');
      await pull();
      report.pulled = true;
      onStage?.call('Looking up addresses');
      await resolvePendingAddresses();
    } on ApiException catch (e) {
      report.error = e.message;
    } finally {
      _running = false;
    }
    return report;
  }

  /// Builds API operations at send time, so they always carry the latest data and version.
  Future<Map<String, dynamic>?> _operation(OutboxOp op) async {
    final rec = await store.record(op.localId);
    if (rec == null) return null;
    final base = {'opId': op.opId, 'entity': op.entity.name, 'action': op.action, 'caseId': op.caseId};
    switch (op.action) {
      case 'upsert':
        return {...base, 'data': {...rec.data, 'baseVersion': rec.baseVersion}};
      case 'create':
        return {...base, 'data': {...rec.data, 'clientId': rec.localId}};
      case 'update':
        if (rec.serverId == null) return null;
        return {...base, 'entityId': rec.serverId, 'data': {...rec.data, 'baseVersion': rec.baseVersion}};
      case 'delete':
        if (rec.serverId == null) return null;
        return {...base, 'entityId': rec.serverId};
    }
    return null;
  }

  Future<void> push(SyncReport report) async {
    final revoked = await store.revokedCases();
    final ops = [for (final o in await store.outbox()) if (!revoked.contains(o.caseId)) o];
    for (var i = 0; i < ops.length; i += 50) {
      final batch = ops.sublist(i, (i + 50).clamp(0, ops.length));
      final payload = <Map<String, dynamic>>[];
      final sent = <String, OutboxOp>{};
      for (final op in batch) {
        final o = await _operation(op);
        if (o == null) continue;
        payload.add(o);
        sent[op.opId] = op;
      }
      if (payload.isEmpty) continue;
      final res = await api.post<Map<String, dynamic>>('/sync/push', data: {'operations': payload});
      for (final r in (res['results'] as List).cast<Map<String, dynamic>>()) {
        final op = sent[r['opId']];
        if (op == null) continue;
        switch (r['status']) {
          case 'applied':
          case 'duplicate':
            await store.markApplied(op, serverId: r['entityId'] as String?, version: r['version'] as int?);
            report.applied++;
          case 'conflict':
            await store.markConflict(op, r['server']);
            report.conflicts++;
          default:
            final details = r['details'] is List ? ': ${(r['details'] as List).join('; ')}' : '';
            await store.markFailed(op, '${r['message'] ?? 'Rejected by server'}$details');
            report.failed++;
        }
      }
    }
  }

  Future<void> uploadAll(SyncReport report, {void Function(String clientId, double p)? onProgress}) async {
    final revoked = await store.revokedCases();
    for (var u in await store.uploads(states: ['pending', 'uploading'])) {
      if (revoked.contains(u.caseId)) continue;
      String? drawingId;
      if (u.drawingLocalId != null) {
        final rec = await store.record(u.drawingLocalId!);
        drawingId = rec?.serverId ?? (rec == null ? u.drawingLocalId : null);
        if (drawingId == null) continue; // drawing not on the server yet
      }
      final file = File(u.filePath);
      if (!await file.exists()) {
        await store.updateUpload(u.clientId, {'state': 'failed', 'error': 'File no longer exists on this device'});
        report.uploadFailed++;
        continue;
      }
      u = await _lookupBeforeUpload(u);
      await store.updateUpload(u.clientId, {'state': 'uploading', 'progress': 0, 'error': null});
      try {
        final form = FormData.fromMap({
          'file': await MultipartFile.fromFile(u.filePath, filename: u.fileName, contentType: DioMediaType.parse(u.mime)),
          'category': u.category,
          'clientId': u.clientId,
          if (u.caption != null && u.caption!.isNotEmpty) 'caption': u.caption,
          if (u.capturedAt != null) 'capturedAt': u.capturedAt,
          // Full stored precision: the exact values captured at shutter time.
          if (u.latitude != null) 'latitude': u.latitude!.toStringAsFixed(8),
          if (u.longitude != null) 'longitude': u.longitude!.toStringAsFixed(8),
          if (u.hasLocation) ...{
            if (u.gpsAccuracy != null) 'accuracyM': u.gpsAccuracy!.toStringAsFixed(2),
            if (u.altitude != null) 'altitudeM': u.altitude!.toStringAsFixed(2),
            if (u.heading != null) 'headingDeg': u.heading!.toStringAsFixed(1),
            'locationAt': ?u.locationAt,
            'locationSource': ?u.locationSource,
            if (u.isMock != null) 'isMock': u.isMock.toString(),
            if (u.address != null) 'detectedAddress': jsonEncode(u.address),
            'geocodedAt': ?u.geocodedAt,
            'geocoder': ?u.geocoder,
          },
          'drawingId': ?drawingId,
          for (final e in PhotoTag(category: u.photoCategory, subcategory: u.photoSubcategory, floor: u.floor, room: u.room).toApi().entries)
            if (e.value != null) e.key: e.value,
          if (u.gpsAccuracy != null) 'gpsAccuracy': u.gpsAccuracy!.toStringAsFixed(2),
          'captureSource': ?u.captureSource,
          if (u.originalSize != null) 'originalSizeBytes': u.originalSize.toString(),
          'compression': ?u.compression,
          if (u.sortOrder != 0) 'sortOrder': u.sortOrder.toString(),
        });
        final res = await api.upload('/cases/${u.caseId}/attachments', form, onProgress: (p) {
          onProgress?.call(u.clientId, p);
        });
        await store.updateUpload(u.clientId, {'state': 'done', 'progress': 1, 'server_id': res['id']});
        report.uploaded++;
      } on ApiException catch (e) {
        if (e.isNetwork) {
          await store.updateUpload(u.clientId, {'state': 'pending', 'progress': 0});
          rethrow;
        }
        await store.updateUpload(u.clientId, {'state': 'failed', 'error': e.message});
        report.uploadFailed++;
      }
    }
  }

  bool get _geocoderConfigured => _formDefs?['maps']?['geocoderConfigured'] == true;
  Map<String, dynamic>? _formDefs;
  Future<void> _loadFormDefs() async => _formDefs ??= await store.getJson<Map<String, dynamic>>('form_definitions');

  /// Best effort: attach an address to a queued photo before it is uploaded (deferred lookup).
  Future<UploadItem> _lookupBeforeUpload(UploadItem u) async {
    await _loadFormDefs();
    if (!u.hasLocation || u.addressState != 'PENDING' || !_geocoderConfigured) return u;
    try {
      final r = await geocoder.reverse(u.latitude!, u.longitude!);
      await store.updateUpload(u.clientId, {
        'address': r.address == null ? null : jsonEncode(r.address),
        'address_state': r.address == null ? 'UNAVAILABLE' : 'DETECTED',
        'geocoded_at': r.at.toUtc().toIso8601String(),
        'geocoder': r.provider,
      });
    } on GeocodeException {
      return u; // stays PENDING; resolved on a later sync
    }
    return (await store.uploads(caseId: u.caseId)).firstWhere((x) => x.clientId == u.clientId);
  }

  /// Sends confirmed / corrected / OCR locations (idempotent by clientId), oldest first,
  /// so a correction can refer to the server id of the record it corrects.
  Future<void> pushLocations(SyncReport report) async {
    final revoked = await store.revokedCases();
    await _loadFormDefs();
    for (final l in await store.locations(states: ['pending'])) {
      if (revoked.contains(l.caseId)) continue;
      String? correctsId = l.correctsId;
      if (correctsId != null) {
        final local = (await store.locations(caseId: l.caseId)).where((x) => x.clientId == correctsId).firstOrNull;
        if (local != null) {
          if (local.serverId == null) continue; // the corrected record is not on the server yet
          correctsId = local.serverId;
        }
      }
      var body = l.toApi();
      if (l.detected == null && l.addressState == 'PENDING' && _geocoderConfigured) {
        try {
          final r = await geocoder.reverse(l.latitude, l.longitude);
          if (r.address != null) body = {...body, 'detectedAddress': r.address, 'geocoder': r.provider, 'geocodedAt': r.at.toUtc().toIso8601String()};
        } on GeocodeException {
          // keep pending
        }
      }
      try {
        final res = await api.post<Map<String, dynamic>>('/cases/${l.caseId}/locations', data: {...body, 'correctsId': ?correctsId});
        await store.updateLocation(l.clientId, {'state': 'synced', 'server_id': res['id'], 'error': null});
        report.applied++;
      } on ApiException catch (e) {
        if (e.isNetwork) rethrow;
        await store.updateLocation(l.clientId, {'state': 'failed', 'error': e.message});
        report.failed++;
      }
    }
  }

  /// Fills in addresses for records captured offline (the server keeps capture time and
  /// lookup time separately, so a late address is never presented as known at capture).
  Future<int> resolvePendingAddresses({int limit = 20}) async {
    _formDefs = null;
    await _loadFormDefs();
    if (!_geocoderConfigured) return 0;
    var done = 0;
    for (final row in await store.db.query('cases')) {
      final c = jsonDecode(row['data'] as String) as Map<String, dynamic>;
      final recs = <Map>[
        for (final a in (c['attachments'] as List? ?? const [])) ...((a as Map)['locations'] as List? ?? const []).cast<Map>(),
        ...((c['locations'] as List?) ?? const []).cast<Map>(),
      ];
      var changed = false;
      for (final r in recs) {
        if (done >= limit) break;
        if (r['addressState'] != 'PENDING' || r['id'] == null) continue;
        try {
          final g = await geocoder.reverse(double.parse('${r['latitude']}'), double.parse('${r['longitude']}'));
          await api.patch<Map<String, dynamic>>('/locations/${r['id']}/detected-address', data: {
            'addressState': g.address == null ? 'UNAVAILABLE' : 'DETECTED',
            'detectedAddress': ?g.address,
            'geocoder': g.provider,
            'geocodedAt': g.at.toUtc().toIso8601String(),
          });
          r['addressState'] = g.address == null ? 'UNAVAILABLE' : 'DETECTED';
          r['detectedAddress'] = g.address;
          done++;
          changed = true;
        } on GeocodeException {
          if (changed) await store.saveCaseSnapshot(c);
          return done;
        } on ApiException {
          continue; // e.g. case locked for edits now
        }
      }
      if (changed) await store.saveCaseSnapshot(c);
      if (done >= limit) break;
    }
    return done;
  }

  Future<void> pull() async {
    final res = await api.get<Map<String, dynamic>>('/sync/pull');
    final active = <String>{};
    for (final c in (res['cases'] as List).cast<Map<String, dynamic>>()) {
      await store.saveCaseSnapshot(c);
      active.add(c['id'] as String);
      await store.purgeSynced(c['id'] as String);
      await store.purgeDoneUploads(c['id'] as String, {for (final a in (c['attachments'] as List? ?? const [])) a['id'] as String});
    }
    await store.pruneCases(active);
    try {
      await store.putJson('form_definitions', await api.get<Map<String, dynamic>>('/config/form-definitions'));
    } on ApiException {
      // keep the cached copy
    }
  }

  /// Fetches a single case (e.g. after a workflow action) into the local cache.
  Future<void> refreshCase(String caseId) async {
    final c = await api.get<Map<String, dynamic>>('/cases/$caseId');
    await store.saveCaseSnapshot(c);
    await store.purgeSynced(caseId);
  }
}
