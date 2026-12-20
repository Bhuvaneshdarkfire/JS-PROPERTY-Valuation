import 'package:dio/dio.dart';
import 'package:dpb_field/core/db/app_database.dart';
import 'package:dpb_field/core/db/local_store.dart';
import 'package:dpb_field/core/db/working_case.dart';
import 'package:dpb_field/core/sync/sync_service.dart';
import 'package:dpb_field/features/attachments/photo_model.dart';
import 'package:dpb_field/features/cases/case_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'dart:io';

import 'helpers/catalog.dart';
import 'sync_service_test.dart' show FakeApi;

class UploadApi extends FakeApi {
  final forms = <Map<String, String>>[];
  final uploadedCases = <String>[];
  @override
  Future<Map<String, dynamic>> upload(String path, FormData form, {void Function(double)? onProgress, CancelToken? cancel}) async {
    uploadedCases.add(path);
    forms.add({for (final f in form.fields) f.key: f.value});
    return {'id': 'srv-${forms.length}'};
  }

  @override
  Future<T> post<T>(String path, {Object? data}) async {
    final ops = ((data as Map)['operations'] as List).cast<Map<String, dynamic>>();
    pushed.addAll(ops);
    return {'results': [for (final o in ops) {'opId': o['opId'], 'status': 'applied', 'entityId': 'x', 'version': 1}]} as T;
  }
}

Map<String, dynamic> snap(String id, {List<Map<String, dynamic>> attachments = const [], List<Map<String, dynamic>> requirements = const []}) => {
      'id': id, 'referenceNo': 'BA-RAMESH-000001', 'status': 'IN_PROGRESS', 'attachments': attachments, 'photoRequirements': requirements,
      'financeCompany': {'id': 'f', 'name': 'Bajaj Finance', 'ticketPrefix': 'BA'}, 'applicantName': 'Ramesh',
      'property': {'propertyType': 'Apartment', 'addressLine1': 'x', 'ownerName': 'o'}, 'inspection': {'inspectedAt': '2026-12-01', 'buildingCondition': 'Good'},
      'measurements': [{'id': 'm'}],
    };

void main() {
  sqfliteFfiInit();
  setUpAll(loadTestCatalog);
  late LocalStore store;

  setUp(() async {
    store = LocalStore(await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi, singleInstance: false));
  });

  test('database upgrade v1 → v2 keeps queued uploads and adds photo columns', () async {
    final dir = await Directory.systemTemp.createTemp('dbup');
    final path = '${dir.path}/v1.db';
    // Build a v1 database exactly as app 1.1.0 created it.
    final v1 = await databaseFactoryFfi.openDatabase(path, options: OpenDatabaseOptions(version: 1, onCreate: (db, _) async {
      await db.execute('CREATE TABLE kv (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      await db.execute('''CREATE TABLE uploads (client_id TEXT PRIMARY KEY, case_id TEXT NOT NULL, file_path TEXT NOT NULL, file_name TEXT NOT NULL,
        mime TEXT NOT NULL, category TEXT NOT NULL, caption TEXT, captured_at TEXT, latitude REAL, longitude REAL, drawing_local_id TEXT,
        state TEXT NOT NULL, progress REAL NOT NULL DEFAULT 0, error TEXT, server_id TEXT, created_at TEXT NOT NULL)''');
      await db.insert('uploads', {'client_id': 'u1', 'case_id': 'c', 'file_path': '/f.jpg', 'file_name': 'f.jpg', 'mime': 'image/jpeg', 'category': 'EXTERIOR_PHOTO', 'state': 'pending', 'created_at': 'now'});
    }));
    await v1.close();
    final upgraded = LocalStore(await AppDatabase.open(path: path, factory: databaseFactoryFfi, singleInstance: false));
    final items = await upgraded.uploads();
    expect(items.single.clientId, 'u1');
    expect(items.single.photoCategory, isNull);
    expect(items.single.sortOrder, 0);
    await upgraded.db.close();
    await dir.delete(recursive: true);
  });

  test('uploads carry classification and capture metadata; nothing is invented', () async {
    await store.saveCaseSnapshot(snap('c1'));
    final f = File('${(await Directory.systemTemp.createTemp('up')).path}/a.jpg')..writeAsBytesSync([1, 2, 3]);
    await store.queueUpload(caseId: 'c1', filePath: f.path, fileName: 'a.jpg', mime: 'image/jpeg', category: 'EXTERIOR_PHOTO',
        tag: const PhotoTag(category: 'FRONT_EXTERIOR', subcategory: 'MAIN_GATE', floor: 'GROUND', room: 'Porch'),
        capturedAt: DateTime.utc(2026, 12, 19, 10), latitude: 13.08, longitude: 80.27, gpsAccuracy: 4.5, captureSource: 'CAMERA', originalSize: 4000000, compression: 'jpeg q80 max 2048px');
    await store.queueUpload(caseId: 'c1', filePath: f.path, fileName: 'b.jpg', mime: 'image/jpeg', category: 'INTERIOR_PHOTO', tag: const PhotoTag(category: 'INTERIORS'), captureSource: 'GALLERY');
    final api = UploadApi();
    await SyncService(api, store).uploadAll(SyncReport());
    expect(api.forms[0], containsPair('photoCategory', 'FRONT_EXTERIOR'));
    expect(api.forms[0], containsPair('photoSubcategory', 'MAIN_GATE'));
    expect(api.forms[0], containsPair('floor', 'GROUND'));
    expect(api.forms[0], containsPair('room', 'Porch'));
    expect(api.forms[0], containsPair('gpsAccuracy', '4.50'));
    expect(api.forms[0], containsPair('captureSource', 'CAMERA'));
    expect(api.forms[0], containsPair('originalSizeBytes', '4000000'));
    // Gallery photo: no capture time or GPS was known, so none is sent.
    expect(api.forms[1].keys, isNot(contains('capturedAt')));
    expect(api.forms[1].keys, isNot(contains('latitude')));
    expect(api.forms[1], containsPair('captureSource', 'GALLERY'));
  });

  test('cases reassigned while offline are kept with their work but no longer sent', () async {
    await store.saveCaseSnapshot(snap('gone'));
    await store.saveCaseSnapshot(snap('keep'));
    await store.saveSingleton('gone', Entity.property, {'ownerName': 'local edit'}, serverVersion: 1);
    final api = UploadApi()..serverCases = [snap('keep')];
    final sync = SyncService(api, store);
    await sync.pull();
    expect(await store.revokedCases(), {'gone'});
    expect(await store.caseSnapshot('gone'), isNotNull); // local work kept for the engineer to see
    await sync.push(SyncReport());
    expect(api.pushed, isEmpty);
    await store.discardCase('gone');
    expect(await store.caseSnapshot('gone'), isNull);
    expect(await store.revokedCases(), isEmpty);
    expect(await store.outbox(), isEmpty);
  });

  test('photo grouping, summary and admin requirements', () {
    final c = mergeCase(
      snap('c', attachments: [
        {'id': 'a1', 'category': 'EXTERIOR_PHOTO', 'photoCategory': 'FRONT_EXTERIOR'},
        {'id': 'a2', 'category': 'SITE_PHOTO', 'photoCategory': 'ROAD_ACCESS'},
        {'id': 'a3', 'category': 'SITE_PHOTO'}, // legacy, unclassified
        {'id': 'd1', 'category': 'DOCUMENT'},
      ], requirements: [{'categoryId': 'ROAD_ACCESS', 'minCount': 2}]),
      const [],
      const [],
    );
    final items = photoItems(c);
    expect(items, hasLength(3));
    final st = categoryStatuses(items, c.photoRequirements);
    expect(st.first.id, 'FRONT_EXTERIOR');
    expect(st.last.id, 'UNCLASSIFIED');
    expect(st.firstWhere((s) => s.id == 'ROAD_ACCESS').missing, isTrue);
    final sum = photoSummary(items, c.photoRequirements);
    expect(sum.categoriesCovered, 2);
    expect(sum.missing.single.label, 'Road & Access Way');
    final p = CaseProgress(c);
    expect(p.photosComplete, isFalse);
    expect(p.readyToSubmit, isFalse);
    expect(c.financeCompanyName, 'Bajaj Finance');
  });

  test('without admin requirements the one-photo rule is unchanged', () {
    final c = mergeCase(snap('c', attachments: [{'id': 'a3', 'category': 'SITE_PHOTO'}]), const [], const []);
    final p = CaseProgress(c);
    expect(p.missingPhotoCategories, isEmpty);
    expect(p.photosComplete, isTrue);
    expect(p.readyToSubmit, isTrue);
  });
}
