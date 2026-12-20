import 'package:dpb_field/core/db/app_database.dart';
import 'package:dpb_field/core/db/local_store.dart';
import 'package:dpb_field/core/db/working_case.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Map<String, dynamic> snapshot() => {
      'id': 'c1',
      'referenceNo': 'DPB-1',
      'status': 'IN_PROGRESS',
      'updatedAt': '2026-12-01T00:00:00Z',
      'property': {'id': 'pr1', 'version': 3, 'ownerName': 'Server Owner', 'city': 'Chennai'},
      'inspection': null,
      'valuation': null,
      'measurements': [
        {'id': 'm1', 'version': 1, 'label': 'Plot', 'category': 'PLOT', 'length': '40.000'},
        {'id': 'm2', 'version': 2, 'label': 'Hall', 'category': 'ROOM'},
      ],
      'drawings': [],
      'attachments': [],
    };

void main() {
  sqfliteFfiInit();
  late LocalStore store;

  setUp(() async {
    final db = await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi, singleInstance: false);
    store = LocalStore(db);
    await store.saveCaseSnapshot(snapshot());
  });

  Future<WorkingCase> working() async => mergeCase((await store.caseSnapshot('c1'))!, await store.records('c1'), await store.uploads(caseId: 'c1'));

  test('singleton edits overlay the snapshot and coalesce into one op', () async {
    await store.saveSingleton('c1', Entity.property, {'ownerName': 'Local Owner'}, serverVersion: 3);
    await store.saveSingleton('c1', Entity.property, {'ownerName': 'Local Owner 2'}, serverVersion: 3);
    final w = await working();
    expect(w.property['ownerName'], 'Local Owner 2');
    expect(w.property['city'], 'Chennai');
    expect(w.property['_state'], 'pending');
    final ops = await store.outbox();
    expect(ops, hasLength(1));
    expect((await store.record(ops.single.localId))!.baseVersion, 3);
  });

  test('items: local create, edit of server item, delete of server item', () async {
    final newId = await store.createItem('c1', Entity.measurement, {'label': 'Kitchen', 'category': 'ROOM'});
    await store.updateItem('c1', Entity.measurement, newId, {'label': 'Kitchen 2', 'category': 'ROOM'});
    await store.updateItem('c1', Entity.measurement, 'm1', {'label': 'Plot (edited)', 'category': 'PLOT'}, serverItem: snapshot()['measurements'][0]);
    await store.deleteItem('c1', Entity.measurement, 'm2', serverItem: snapshot()['measurements'][1]);

    final w = await working();
    expect(w.measurements.map((m) => m['label']), ['Plot (edited)', 'Kitchen 2']);
    final ops = await store.outbox();
    expect(ops.map((o) => o.action), ['create', 'update', 'delete']); // edits to an unsynced create don't add ops
  });

  test('deleting an unsynced create removes it entirely', () async {
    final id = await store.createItem('c1', Entity.measurement, {'label': 'Tmp', 'category': 'OTHER'});
    await store.deleteItem('c1', Entity.measurement, id);
    expect(await store.outbox(), isEmpty);
    expect((await working()).measurements, hasLength(2));
  });

  test('applied, conflict, keep-mine and use-server flows', () async {
    await store.saveSingleton('c1', Entity.property, {'ownerName': 'Mine'}, serverVersion: 3);
    final op = (await store.outbox()).single;
    await store.markConflict(op, {'id': 'pr1', 'version': 5, 'ownerName': 'Theirs'});
    expect((await working()).conflictCount, 1);
    expect(await store.outbox(), isEmpty); // conflicted ops are not re-sent automatically

    await store.resolveKeepMine(op.localId);
    final rec = (await store.record(op.localId))!;
    expect(rec.baseVersion, 5);
    expect(rec.state, SyncState.pending);
    final op2 = (await store.outbox()).single;
    expect(op2.opId, isNot(op.opId));

    await store.markApplied(op2, version: 6);
    expect((await store.record(op.localId))!.state, SyncState.synced);
    await store.purgeSynced('c1');
    expect(await store.records('c1'), isEmpty);

    await store.saveSingleton('c1', Entity.property, {'ownerName': 'Again'}, serverVersion: 6);
    final op3 = (await store.outbox()).single;
    await store.markConflict(op3, {'id': 'pr1', 'version': 7});
    await store.resolveUseServer(op3.localId);
    expect((await working()).property['ownerName'], 'Server Owner');
    expect(await store.outbox(states: ['pending', 'conflict']), isEmpty);
  });

  test('failed ops can be retried', () async {
    await store.saveSingleton('c1', Entity.inspection, {'observations': 'x'}, serverVersion: 0);
    await store.markFailed((await store.outbox()).single, 'bad');
    expect(await store.outbox(), isEmpty);
    expect((await working()).failedCount, 1);
    await store.retryFailed();
    expect(await store.outbox(), hasLength(1));
  });

  test('cases with unsynced work are not pruned', () async {
    await store.saveCaseSnapshot({...snapshot(), 'id': 'c2', 'referenceNo': 'DPB-2'});
    await store.saveSingleton('c1', Entity.valuation, {'remarks': 'x'}, serverVersion: 0);
    await store.pruneCases({});
    expect(await store.caseSnapshot('c1'), isNotNull);
    expect(await store.caseSnapshot('c2'), isNull);
  });
}
