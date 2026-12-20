// Mobile ↔ backend integration test. Runs the real ApiClient + LocalStore +
// SyncService against a live API. Started by scripts/mobile-integration.sh,
// which boots the API on a throwaway database. Skipped when DPB_API_URL is unset.
import 'dart:io';

import 'package:dpb_field/core/api/api_client.dart';
import 'package:dpb_field/core/auth/token_store.dart';
import 'package:dpb_field/core/db/app_database.dart';
import 'package:dpb_field/core/db/local_store.dart';
import 'package:dpb_field/core/db/working_case.dart';
import 'package:dpb_field/core/sync/sync_service.dart';
import 'package:dpb_field/features/drawing/drawing_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class MemoryTokens extends TokenStore {
  String? a, r;
  @override
  Future<String?> get accessToken async => a;
  @override
  Future<String?> get refreshToken async => r;
  @override
  Future<void> save(String access, String refresh) async {
    a = access;
    r = refresh;
  }

  @override
  Future<void> clear() async => a = r = null;
}

final apiUrl = Platform.environment['DPB_API_URL'];
const png = [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00,
  0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0xDA, 0x63, 0xF8, 0xFF, 0xFF, 0x3F, 0x00, 0x05, 0xFE, 0x02, 0xFE, 0xA7, 0xD6, 0xA4,
  0x56, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

void main() {
  sqfliteFfiInit();

  test('offline edits, uploads, conflict resolution, token refresh and submission against the live API', () async {
    final tokens = MemoryTokens();
    final api = ApiClient(tokens, baseUrl: apiUrl);
    final store = LocalStore(await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi, singleInstance: false));
    final sync = SyncService(api, store);

    final login = await api.post<Map<String, dynamic>>('/auth/login', data: {'email': 'engineer1@dpb.local', 'password': Platform.environment['SEED_DEFAULT_PASSWORD'] ?? 'ChangeMe@123'});
    await tokens.save(login['accessToken'], login['refreshToken']);

    // 1. Download assigned cases.
    await sync.pull();
    final snap = (await store.allCaseSnapshots()).firstWhere((c) => c['referenceNo'] == 'DPB-2026-00001');
    final caseId = snap['id'] as String;
    Future<WorkingCase> working() async => mergeCase((await store.caseSnapshot(caseId))!, await store.records(caseId), await store.uploads(caseId: caseId));
    expect((await working()).status, 'ASSIGNED');

    // 2. Work "offline": everything goes to the local queue.
    await store.saveSingleton(caseId, Entity.property, {'propertyType': 'Independent House', 'ownerPhone': '+91 98765 43210', 'documentRefs': [{'type': 'Sale Deed', 'number': 'SD-1/2020'}]}, serverVersion: (await working()).serverVersion(Entity.property));
    await store.saveSingleton(caseId, Entity.inspection, {'inspectedAt': DateTime.now().toUtc().toIso8601String(), 'buildingCondition': 'Good', 'amenities': ['Water Supply']}, serverVersion: 0);
    await store.createItem(caseId, Entity.measurement, {'category': 'PLOT', 'label': 'Plot', 'length': 40, 'width': 60, 'lengthUnit': 'FT', 'areaUnit': 'SQFT'});
    final doc = DrawingDoc.fromJson({
      'unit': 'FT',
      'points': [{'id': 'p1', 'x': 0, 'y': 0}, {'id': 'p2', 'x': 100, 'y': 0}, {'id': 'p3', 'x': 100, 'y': 100}, {'id': 'p4', 'x': 0, 'y': 100}],
      'segments': [{'id': 's1', 'a': 'p1', 'b': 'p2', 'length': 40}, {'id': 's2', 'a': 'p2', 'b': 'p3'}, {'id': 's3', 'a': 'p3', 'b': 'p4'}, {'id': 's4', 'a': 'p4', 'b': 'p1'}],
      'shapes': [{'id': 'b', 'kind': 'boundary', 'pointIds': ['p1', 'p2', 'p3', 'p4'], 'closed': true}],
    });
    final scaled = doc.copyWith(scale: doc.scaleFrom('s1'));
    final drawingLocal = await store.createItem(caseId, Entity.drawing, {'name': 'Site plan', 'data': scaled.toJson()});
    final dir = await Directory.systemTemp.createTemp('dpb-mobile-it');
    final photo = File('${dir.path}/front.png')..writeAsBytesSync(png);
    await store.queueUpload(caseId: caseId, filePath: photo.path, fileName: 'front.png', mime: 'image/png', category: 'EXTERIOR_PHOTO', caption: 'Front');
    await store.queueUpload(caseId: caseId, filePath: photo.path, fileName: 'plan.png', mime: 'image/png', category: 'DRAWING_EXPORT', drawingLocalId: drawingLocal);

    // 3. Sync.
    final r1 = await sync.syncAll();
    expect(r1.ok, isTrue, reason: r1.summary());
    expect(r1.applied, 4);
    expect(r1.uploaded, 2);
    expect(await store.outbox(states: ['pending', 'failed', 'conflict']), isEmpty);
    var c = await working();
    expect(c.status, 'IN_PROGRESS'); // first edit started the inspection on the server
    expect(c.property['ownerPhone'], '+91 98765 43210');
    expect(c.measurements.single['area'], '2400');
    expect(c.drawings.single['totalArea'], '1600');
    expect(c.drawings.single['previewFileId'], isNotNull);
    expect(c.photos.single['caption'], 'Front');
    expect(c.records, isEmpty);

    // 4. Conflict: the server copy changes after this device downloaded it.
    final serverProp = await api.get<Map<String, dynamic>>('/cases/$caseId/property');
    await api.put('/cases/$caseId/property', data: {'baseVersion': serverProp['version'], 'ownerName': 'Changed elsewhere'});
    await store.saveSingleton(caseId, Entity.property, {'ownerName': 'Changed on device'}, serverVersion: c.serverVersion(Entity.property));
    final r2 = await sync.syncAll();
    expect(r2.conflicts, 1);
    final conflicted = (await store.records(caseId)).single;
    expect(conflicted.conflict!['ownerName'], 'Changed elsewhere');
    await store.resolveKeepMine(conflicted.localId);
    final r3 = await sync.syncAll();
    expect(r3.ok, isTrue, reason: r3.summary());
    c = await working();
    expect(c.property['ownerName'], 'Changed on device');

    // 5. Expired/invalid access token is refreshed transparently (with rotation).
    final oldRefresh = tokens.r;
    tokens.a = 'invalid.token.value';
    final me = await api.get<Map<String, dynamic>>('/auth/me');
    expect(me['email'], 'engineer1@dpb.local');
    expect(tokens.r, isNot(oldRefresh));

    // 6. Submit.
    final check = await api.get<Map<String, dynamic>>('/cases/$caseId/submission-check');
    expect(check['problems'], isEmpty);
    await api.post('/cases/$caseId/transitions', data: {'action': 'submit'});
    await sync.refreshCase(caseId);
    expect((await working()).status, 'SUBMITTED');
    expect((await working()).editable, isFalse);
  }, skip: apiUrl == null ? 'Set DPB_API_URL (see scripts/mobile-integration.sh)' : false, timeout: const Timeout(Duration(minutes: 2)));
}
