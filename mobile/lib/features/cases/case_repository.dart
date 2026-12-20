import 'dart:io';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_exception.dart';
import '../../core/db/local_store.dart';
import '../../core/location/location_fix.dart';
import '../../core/db/working_case.dart';
import '../../core/providers.dart';

/// Engineer-side operations on a case. Edits are saved locally first (offline-safe);
/// workflow actions (submit/resubmit) require connectivity.
class CaseRepository {
  CaseRepository(this.ref);
  final Ref ref;

  LocalStore get _store => ref.read(localStoreProvider);
  void _changed() => ref.read(dataRevisionProvider.notifier).bump();

  Future<void> saveSingleton(WorkingCase c, Entity e, Map<String, dynamic> dto) async {
    await _store.saveSingleton(c.id, e, dto, serverVersion: c.serverVersion(e));
    _changed();
  }

  Future<String> createItem(String caseId, Entity e, Map<String, dynamic> dto) async {
    final id = await _store.createItem(caseId, e, dto);
    _changed();
    return id;
  }

  Future<void> updateItem(String caseId, Entity e, Map<String, dynamic> item, Map<String, dynamic> dto) async {
    await _store.updateItem(caseId, e, item['_localId'] as String, dto, serverItem: item['_state'] == 'synced' ? item : null);
    _changed();
  }

  Future<void> deleteItem(String caseId, Entity e, Map<String, dynamic> item) async {
    await _store.deleteItem(caseId, e, item['_localId'] as String, serverItem: item['_state'] == 'synced' ? item : null);
    _changed();
  }

  Future<void> queueUpload({
    required String caseId,
    required String filePath,
    required String fileName,
    required String mime,
    required String category,
    String? caption,
    DateTime? capturedAt,
    double? latitude,
    double? longitude,
    String? drawingLocalId,
    PhotoTag? tag,
    double? gpsAccuracy,
    String? captureSource,
    int? originalSize,
    String? compression,
    LocationFix? fix,
    Address? address,
    DateTime? geocodedAt,
    String? geocoder,
  }) async {
    await _store.queueUpload(
        caseId: caseId, filePath: filePath, fileName: fileName, mime: mime, category: category, caption: caption,
        capturedAt: capturedAt, latitude: latitude, longitude: longitude, drawingLocalId: drawingLocalId,
        tag: tag, gpsAccuracy: gpsAccuracy, captureSource: captureSource, originalSize: originalSize, compression: compression,
        fix: fix, address: address, geocodedAt: geocodedAt, geocoder: geocoder);
    _changed();
  }

  /// Saves a confirmed / corrected / OCR location on the device; sync sends it later.
  Future<String> addLocation({
    required String caseId,
    required String type,
    required double latitude,
    required double longitude,
    required String source,
    LocationFix? fix,
    Address? detected,
    Address? confirmed,
    String? addressState,
    String? geocoder,
    DateTime? geocodedAt,
    String? remarks,
    String? correctsId,
    String? attachmentId,
  }) async {
    final id = await _store.addLocation(
        caseId: caseId, type: type, latitude: latitude, longitude: longitude, source: source, fix: fix, detected: detected, confirmed: confirmed,
        addressState: addressState, geocoder: geocoder, geocodedAt: geocodedAt, remarks: remarks, correctsId: correctsId, attachmentId: attachmentId);
    _changed();
    return id;
  }

  /// Address text / explanation on a location. Local (unsynced) records are edited in place;
  /// synced ones are updated on the server (needs a connection). Coordinates never change.
  Future<void> updateLocationText(String caseId, Map<String, dynamic> rec, {Address? confirmed, String? addressState, String? remarks}) async {
    if (rec['_local'] == true && rec['_state'] != 'synced') {
      await _store.updateLocation(rec['clientId'] as String, {
        if (confirmed != null) 'confirmed_address': jsonEncode(confirmed),
        'address_state': ?addressState,
        'remarks': ?remarks,
      });
    } else {
      final id = rec['id'] as String;
      final api = ref.read(apiClientProvider);
      if (confirmed != null) await api.patch('/locations/$id/address', data: {'confirmedAddress': confirmed, 'addressState': addressState ?? 'CONFIRMED'});
      if (remarks != null) await api.patch('/locations/$id/explanation', data: {'engineerRemarks': remarks});
      await ref.read(syncServiceProvider).refreshCase(caseId);
    }
    _changed();
  }

  /// Re-tag queued (not yet uploaded) photos; works offline.
  Future<void> retagUploads(List<String> clientIds, PhotoTag tag, {required String legacyCategory}) async {
    for (final id in clientIds) {
      await _store.updateUpload(id, {...tag.toRow(), 'category': legacyCategory});
    }
    _changed();
  }

  /// Re-tag uploaded photos on the server (needs a connection).
  Future<void> retagAttachments(String caseId, List<String> ids, Map<String, Object?> tag) async {
    await ref.read(apiClientProvider).patch('/cases/$caseId/attachments/bulk', data: {'ids': ids, ...tag});
    await ref.read(syncServiceProvider).refreshCase(caseId);
    _changed();
  }

  Future<void> deleteAttachments(String caseId, List<String> ids) async {
    await ref.read(apiClientProvider).post('/cases/$caseId/attachments/bulk-delete', data: {'ids': ids});
    await ref.read(syncServiceProvider).refreshCase(caseId);
    _changed();
  }

  Future<void> discardLocalCase(String caseId) async {
    for (final f in await _store.discardCase(caseId)) {
      try {
        await File(f).delete();
      } catch (_) {}
    }
    _changed();
  }

  Future<void> removeUpload(String clientId) async {
    await _store.removeUpload(clientId);
    _changed();
  }

  Future<void> retryUpload(String clientId) async {
    await _store.updateUpload(clientId, {'state': 'pending', 'error': null, 'progress': 0});
    _changed();
  }

  Future<void> deleteAttachment(String attachmentId, String caseId) async {
    await ref.read(apiClientProvider).delete('/attachments/$attachmentId');
    await ref.read(syncServiceProvider).refreshCase(caseId);
    _changed();
  }

  /// Server-side checklist of what is still missing before submission.
  Future<List<String>> submissionProblems(String caseId) async {
    final r = await ref.read(apiClientProvider).get<Map<String, dynamic>>('/cases/$caseId/submission-check');
    return List<String>.from(r['problems'] as List);
  }

  /// Syncs this engineer's pending work, then runs submit/resubmit on the server.
  Future<void> submit(WorkingCase c, {String? comment}) async {
    final report = await ref.read(syncControllerProvider.notifier).sync();
    if (report.error != null) throw ApiException(report.error!);
    if (await _store.hasUnsyncedWork(c.id)) {
      throw ApiException('Some changes or files for this case have not reached the server. Resolve them on the Sync screen and try again.');
    }
    final fresh = await ref.read(apiClientProvider).get<Map<String, dynamic>>('/cases/${c.id}');
    final action = fresh['status'] == 'CORRECTION_REQUIRED' ? 'resubmit' : 'submit';
    await ref.read(apiClientProvider).post('/cases/${c.id}/transitions', data: {
      'action': action,
      if (comment != null && comment.trim().isNotEmpty) 'comment': comment.trim(),
      'expectedVersion': fresh['version'],
    });
    await ref.read(syncServiceProvider).refreshCase(c.id);
    _changed();
  }

  Future<void> startInspection(String caseId) async {
    await ref.read(apiClientProvider).post('/cases/$caseId/transitions', data: {'action': 'start'});
    await ref.read(syncServiceProvider).refreshCase(caseId);
    _changed();
  }

  Future<List<dynamic>> history(String caseId) => ref.read(apiClientProvider).get<List<dynamic>>('/cases/$caseId/history');
}

final caseRepositoryProvider = Provider<CaseRepository>(CaseRepository.new);
