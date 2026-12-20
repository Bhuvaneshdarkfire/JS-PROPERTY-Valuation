import 'package:dpb_field/core/api/api_client.dart';
import 'package:dpb_field/core/auth/token_store.dart';
import 'package:dpb_field/core/db/app_database.dart';
import 'package:dpb_field/core/db/local_store.dart';
import 'package:dpb_field/core/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Minimal in-memory stand-in for the backend sync endpoints.
class FakeApi extends ApiClient {
  FakeApi() : super(TokenStore(), baseUrl: 'http://fake');
  final pushed = <Map<String, dynamic>>[];
  Map<String, dynamic> Function(Map<String, dynamic> op)? respond;
  List<Map<String, dynamic>> serverCases = [];

  @override
  Future<T> post<T>(String path, {Object? data}) async {
    final ops = ((data as Map)['operations'] as List).cast<Map<String, dynamic>>();
    pushed.addAll(ops);
    return {'results': ops.map((o) => respond!(o)).toList()} as T;
  }

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async {
    if (path == '/sync/pull') return {'activeCaseIds': serverCases.map((c) => c['id']).toList(), 'cases': serverCases} as T;
    return <String, dynamic>{'propertyTypes': []} as T;
  }
}

void main() {
  sqfliteFfiInit();
  late LocalStore store;
  late FakeApi api;

  setUp(() async {
    store = LocalStore(await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi, singleInstance: false));
    api = FakeApi();
    await store.saveCaseSnapshot({'id': 'c1', 'referenceNo': 'R1', 'status': 'IN_PROGRESS', 'property': {'id': 'p', 'version': 2}, 'attachments': []});
  });

  test('pushes ops with baseVersion/clientId and records results', () async {
    await store.saveSingleton('c1', Entity.property, {'ownerName': 'A'}, serverVersion: 2);
    final mId = await store.createItem('c1', Entity.measurement, {'label': 'Plot', 'category': 'PLOT'});
    await store.saveSingleton('c1', Entity.inspection, {'observations': 'o'}, serverVersion: 0);
    api.respond = (o) => switch (o['entity']) {
          'property' => {'opId': o['opId'], 'status': 'applied', 'entityId': 'p', 'version': 3},
          'measurement' => {'opId': o['opId'], 'status': 'applied', 'entityId': 'srv-m', 'version': 1},
          _ => {'opId': o['opId'], 'status': 'conflict', 'server': {'id': 'i', 'version': 4}},
        };
    final report = SyncReport();
    await SyncService(api, store).push(report);

    expect(api.pushed[0]['data'], {'ownerName': 'A', 'baseVersion': 2});
    expect(api.pushed[1]['data']['clientId'], mId);
    expect(report.applied, 2);
    expect(report.conflicts, 1);
    expect((await store.record(mId))!.serverId, 'srv-m');
    expect(await store.outbox(), isEmpty);
    expect(await store.outbox(states: ['conflict']), hasLength(1));
  });

  test('pull refreshes snapshots and purges synced records', () async {
    await store.saveSingleton('c1', Entity.property, {'ownerName': 'A'}, serverVersion: 2);
    api.respond = (o) => {'opId': o['opId'], 'status': 'applied', 'entityId': 'p', 'version': 3};
    api.serverCases = [
      {'id': 'c1', 'referenceNo': 'R1', 'status': 'IN_PROGRESS', 'property': {'id': 'p', 'version': 3, 'ownerName': 'A'}, 'attachments': []},
    ];
    final r = await SyncService(api, store).syncAll();
    expect(r.ok, isTrue);
    expect(await store.records('c1'), isEmpty);
    expect(((await store.caseSnapshot('c1'))!['property'] as Map)['version'], 3);
  });
}
