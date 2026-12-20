import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../location/location_fix.dart';

/// Entities that can be edited offline.
enum Entity { property, inspection, valuation, measurement, drawing }

bool isSingleton(Entity e) => e == Entity.property || e == Entity.inspection || e == Entity.valuation;

/// Lifecycle of a local edit as shown to the engineer.
enum SyncState { local, pending, synced, failed, conflict }

class LocalRecord {
  LocalRecord({
    required this.localId,
    required this.caseId,
    required this.entity,
    required this.data,
    required this.state,
    this.serverId,
    this.baseVersion = 0,
    this.conflict,
    this.error,
    this.deleted = false,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now();

  final String localId;
  final String caseId;
  final Entity entity;
  final String? serverId;
  final int baseVersion;
  final Map<String, dynamic> data;
  final SyncState state;
  final Map<String, dynamic>? conflict;
  final String? error;
  final bool deleted;
  final DateTime updatedAt;

  static LocalRecord fromRow(Map<String, Object?> r) => LocalRecord(
        localId: r['local_id'] as String,
        caseId: r['case_id'] as String,
        entity: Entity.values.byName(r['entity'] as String),
        serverId: r['server_id'] as String?,
        baseVersion: r['base_version'] as int,
        data: jsonDecode(r['data'] as String) as Map<String, dynamic>,
        state: SyncState.values.byName(r['state'] as String),
        conflict: r['conflict'] == null ? null : jsonDecode(r['conflict'] as String) as Map<String, dynamic>?,
        error: r['error'] as String?,
        deleted: (r['deleted'] as int) == 1,
        updatedAt: DateTime.parse(r['updated_at'] as String),
      );
}

class OutboxOp {
  OutboxOp({required this.seq, required this.opId, required this.caseId, required this.entity, required this.action, required this.localId, required this.state, this.error, this.attempts = 0});
  final int seq;
  final String opId;
  final String caseId;
  final Entity entity;
  final String action; // upsert | create | update | delete
  final String localId;
  final String state; // pending | failed | conflict
  final String? error;
  final int attempts;

  static OutboxOp fromRow(Map<String, Object?> r) => OutboxOp(
        seq: r['seq'] as int,
        opId: r['op_id'] as String,
        caseId: r['case_id'] as String,
        entity: Entity.values.byName(r['entity'] as String),
        action: r['action'] as String,
        localId: r['local_id'] as String,
        state: r['state'] as String,
        error: r['error'] as String?,
        attempts: r['attempts'] as int,
      );
}

/// Photo classification (ids from the shared catalogue).
class PhotoTag {
  const PhotoTag({this.category, this.subcategory, this.floor, this.room});
  final String? category, subcategory, floor, room;
  Map<String, Object?> toRow() => {'photo_category': category, 'photo_subcategory': subcategory, 'floor': floor, 'room': room};
  Map<String, Object?> toApi() => {'photoCategory': category, 'photoSubcategory': subcategory, 'floor': floor, 'room': room};
}

class UploadItem {
  UploadItem.fromRow(Map<String, Object?> r)
      : clientId = r['client_id'] as String,
        caseId = r['case_id'] as String,
        filePath = r['file_path'] as String,
        fileName = r['file_name'] as String,
        mime = r['mime'] as String,
        category = r['category'] as String,
        caption = r['caption'] as String?,
        capturedAt = r['captured_at'] as String?,
        latitude = r['latitude'] as double?,
        longitude = r['longitude'] as double?,
        drawingLocalId = r['drawing_local_id'] as String?,
        state = r['state'] as String,
        progress = (r['progress'] as num).toDouble(),
        error = r['error'] as String?,
        serverId = r['server_id'] as String?,
        photoCategory = r['photo_category'] as String?,
        photoSubcategory = r['photo_subcategory'] as String?,
        floor = r['floor'] as String?,
        room = r['room'] as String?,
        gpsAccuracy = (r['gps_accuracy'] as num?)?.toDouble(),
        captureSource = r['capture_source'] as String?,
        originalSize = r['original_size'] as int?,
        compression = r['compression'] as String?,
        sortOrder = (r['sort_order'] as int?) ?? 0,
        altitude = (r['altitude'] as num?)?.toDouble(),
        heading = (r['heading'] as num?)?.toDouble(),
        locationAt = r['location_at'] as String?,
        locationSource = r['location_source'] as String?,
        isMock = r['is_mock'] == null ? null : r['is_mock'] == 1,
        address = cleanAddress(r['address']),
        addressState = r['address_state'] as String?,
        geocodedAt = r['geocoded_at'] as String?,
        geocoder = r['geocoder'] as String?;

  final double? altitude, heading;
  final String? locationAt, locationSource, addressState, geocodedAt, geocoder;
  final bool? isMock;
  final Address? address;
  bool get hasLocation => latitude != null && longitude != null;

  final String clientId, caseId, filePath, fileName, mime, category, state;
  final String? caption, capturedAt, drawingLocalId, error, serverId;
  final String? photoCategory, photoSubcategory, floor, room, captureSource, compression;
  final double? latitude, longitude, gpsAccuracy;
  final int? originalSize;
  final int sortOrder;
  final double progress;
  bool get isPhoto => category.endsWith('_PHOTO');
}

/// All offline persistence. Edits are written as [LocalRecord]s and queued in the
/// outbox; the sync service later turns them into API operations.
class LocalStore {
  LocalStore(this.db, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();
  final Database db;
  final Uuid _uuid;

  String newId() => _uuid.v4();
  String _now() => DateTime.now().toUtc().toIso8601String();

  // ───────── key/value ─────────
  Future<void> putJson(String key, Object value) =>
      db.insert('kv', {'key': key, 'value': jsonEncode(value)}, conflictAlgorithm: ConflictAlgorithm.replace);
  Future<T?> getJson<T>(String key) async {
    final r = await db.query('kv', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : jsonDecode(r.first['value'] as String) as T;
  }

  // ───────── case snapshots ─────────
  Future<void> saveCaseSnapshot(Map<String, dynamic> c) => db.insert(
        'cases',
        {'id': c['id'], 'data': jsonEncode(c), 'status': c['status'], 'reference_no': c['referenceNo'], 'updated_at': c['updatedAt'], 'synced_at': _now()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<Map<String, dynamic>?> caseSnapshot(String id) async {
    final r = await db.query('cases', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : jsonDecode(r.first['data'] as String) as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> allCaseSnapshots() async {
    final rows = await db.query('cases', orderBy: 'updated_at DESC');
    return rows.map((r) => jsonDecode(r['data'] as String) as Map<String, dynamic>).toList();
  }

  Future<DateTime?> caseSyncedAt(String id) async {
    final r = await db.query('cases', columns: ['synced_at'], where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : DateTime.parse(r.first['synced_at'] as String);
  }

  /// Removes cases that are no longer assigned, unless they still hold unsynced work.
  /// Removes cases the server no longer lists. A case that still has unsynced local
  /// work is kept but marked revoked (e.g. reassigned while offline) so the engineer
  /// can see what happened; its queued work is no longer sent.
  Future<void> pruneCases(Set<String> keep) async {
    final rows = await db.query('cases', columns: ['id']);
    final revoked = <String>[];
    for (final r in rows) {
      final id = r['id'] as String;
      if (keep.contains(id)) continue;
      if (await hasUnsyncedWork(id)) {
        revoked.add(id);
        continue;
      }
      await db.delete('cases', where: 'id = ?', whereArgs: [id]);
      await db.delete('records', where: 'case_id = ?', whereArgs: [id]);
    }
    await putJson('revoked_cases', revoked);
  }

  Future<Set<String>> revokedCases() async => {...?(await getJson<List>('revoked_cases'))?.cast<String>()};

  /// Deletes every local trace of a case (snapshot, edits, queue, uploads). Returns the
  /// file paths of queued uploads so the caller can delete them from disk.
  Future<List<String>> discardCase(String caseId) async {
    final files = [for (final u in await uploads(caseId: caseId)) u.filePath];
    await db.transaction((tx) async {
      for (final t in ['cases', 'records', 'outbox', 'uploads', 'locations']) {
        await tx.delete(t, where: t == 'cases' ? 'id = ?' : 'case_id = ?', whereArgs: [caseId]);
      }
    });
    await putJson('revoked_cases', [...(await revokedCases())..remove(caseId)]);
    return files;
  }

  // ───────── records + outbox ─────────
  Future<LocalRecord?> record(String localId) async {
    final r = await db.query('records', where: 'local_id = ?', whereArgs: [localId]);
    return r.isEmpty ? null : LocalRecord.fromRow(r.first);
  }

  Future<List<LocalRecord>> records(String caseId, [Entity? entity]) async {
    final rows = await db.query('records',
        where: entity == null ? 'case_id = ?' : 'case_id = ? AND entity = ?', whereArgs: entity == null ? [caseId] : [caseId, entity.name], orderBy: 'updated_at');
    return rows.map(LocalRecord.fromRow).toList();
  }

  static String singletonId(String caseId, Entity e) => '${e.name}:$caseId';

  /// Saves a full DTO for property / inspection / valuation and queues an upsert.
  /// [serverVersion] is the version of the server copy the engineer started from.
  Future<void> saveSingleton(String caseId, Entity e, Map<String, dynamic> data, {required int serverVersion}) async {
    assert(isSingleton(e));
    final id = singletonId(caseId, e);
    await db.transaction((tx) async {
      final existing = await tx.query('records', where: 'local_id = ?', whereArgs: [id]);
      final keepConflict = existing.isNotEmpty && existing.first['state'] == SyncState.conflict.name;
      final unsynced = existing.isNotEmpty && existing.first['state'] != SyncState.synced.name;
      final base = unsynced ? existing.first['base_version'] as int : serverVersion;
      // Several forms edit the same record (e.g. property + owner): merge unsynced changes.
      final merged = unsynced ? {...jsonDecode(existing.first['data'] as String) as Map<String, dynamic>, ...data} : data;
      await tx.insert(
        'records',
        {
          'local_id': id, 'case_id': caseId, 'entity': e.name, 'server_id': null, 'base_version': base, 'data': jsonEncode(merged),
          'state': keepConflict ? SyncState.conflict.name : SyncState.pending.name,
          'conflict': keepConflict ? existing.first['conflict'] : null, 'error': null, 'deleted': 0, 'updated_at': _now(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _ensureOp(tx, caseId, e, keepConflict ? null : 'upsert', id);
    });
  }

  /// Creates a new measurement/drawing locally. Returns its local id (also used as server clientId).
  Future<String> createItem(String caseId, Entity e, Map<String, dynamic> data) async {
    final id = newId();
    await db.transaction((tx) async {
      await tx.insert('records', {
        'local_id': id, 'case_id': caseId, 'entity': e.name, 'server_id': null, 'base_version': 0, 'data': jsonEncode(data),
        'state': SyncState.pending.name, 'deleted': 0, 'updated_at': _now(),
      });
      await _insertOp(tx, caseId, e, 'create', id);
    });
    return id;
  }

  /// Edits a measurement/drawing. [serverItem] is the server copy when editing an item
  /// not yet tracked locally (its id becomes the local id).
  Future<void> updateItem(String caseId, Entity e, String localId, Map<String, dynamic> data, {Map<String, dynamic>? serverItem}) async {
    await db.transaction((tx) async {
      final rows = await tx.query('records', where: 'local_id = ?', whereArgs: [localId]);
      if (rows.isEmpty) {
        if (serverItem == null) throw StateError('Unknown item $localId');
        await tx.insert('records', {
          'local_id': localId, 'case_id': caseId, 'entity': e.name, 'server_id': serverItem['id'], 'base_version': serverItem['version'],
          'data': jsonEncode(data), 'state': SyncState.pending.name, 'deleted': 0, 'updated_at': _now(),
        });
        await _insertOp(tx, caseId, e, 'update', localId);
        return;
      }
      final rec = LocalRecord.fromRow(rows.first);
      final state = rec.state == SyncState.conflict ? SyncState.conflict : SyncState.pending;
      await tx.update('records', {'data': jsonEncode(data), 'state': state.name, 'error': null, 'updated_at': _now()}, where: 'local_id = ?', whereArgs: [localId]);
      // Not yet created on the server → the pending create op will send the latest data.
      if (rec.serverId != null && state != SyncState.conflict) await _ensureOp(tx, caseId, e, 'update', localId);
    });
  }

  Future<void> deleteItem(String caseId, Entity e, String localId, {Map<String, dynamic>? serverItem}) async {
    await db.transaction((tx) async {
      final rows = await tx.query('records', where: 'local_id = ?', whereArgs: [localId]);
      final serverId = rows.isNotEmpty ? rows.first['server_id'] as String? : serverItem?['id'] as String?;
      await tx.delete('outbox', where: 'local_id = ?', whereArgs: [localId]);
      if (serverId == null) {
        await tx.delete('records', where: 'local_id = ?', whereArgs: [localId]);
        return;
      }
      await tx.insert(
        'records',
        {
          'local_id': localId, 'case_id': caseId, 'entity': e.name, 'server_id': serverId,
          'base_version': rows.isNotEmpty ? rows.first['base_version'] : serverItem?['version'] ?? 0,
          'data': rows.isNotEmpty ? rows.first['data'] : jsonEncode(serverItem ?? {}),
          'state': SyncState.pending.name, 'deleted': 1, 'updated_at': _now(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _insertOp(tx, caseId, e, 'delete', localId);
    });
  }

  Future<void> _ensureOp(Transaction tx, String caseId, Entity e, String? action, String localId) async {
    if (action == null) return;
    final existing = await tx.query('outbox', where: 'local_id = ?', whereArgs: [localId]);
    if (existing.isEmpty) {
      await _insertOp(tx, caseId, e, action, localId);
    } else if (existing.first['state'] == 'failed') {
      // Retry a failed op with the latest data and a fresh op id.
      await tx.update('outbox', {'state': 'pending', 'error': null, 'op_id': newId()}, where: 'local_id = ?', whereArgs: [localId]);
    }
  }

  Future<void> _insertOp(Transaction tx, String caseId, Entity e, String action, String localId) => tx.insert('outbox', {
        'op_id': newId(), 'case_id': caseId, 'entity': e.name, 'action': action, 'local_id': localId, 'state': 'pending', 'attempts': 0, 'created_at': _now(),
      });

  Future<List<OutboxOp>> outbox({String? caseId, List<String> states = const ['pending']}) async {
    final where = ['state IN (${List.filled(states.length, '?').join(',')})', if (caseId != null) 'case_id = ?'].join(' AND ');
    final rows = await db.query('outbox', where: where, whereArgs: [...states, ?caseId], orderBy: 'seq');
    return rows.map(OutboxOp.fromRow).toList();
  }

  /// Applied on the server: record the server id/version and drop the op.
  Future<void> markApplied(OutboxOp op, {String? serverId, int? version}) => db.transaction((tx) async {
        await tx.delete('outbox', where: 'op_id = ?', whereArgs: [op.opId]);
        if (op.action == 'delete') {
          await tx.delete('records', where: 'local_id = ?', whereArgs: [op.localId]);
          return;
        }
        final values = <String, Object?>{'state': SyncState.synced.name, 'error': null, 'conflict': null};
        if (serverId != null) values['server_id'] = serverId;
        if (version != null) values['base_version'] = version;
        await tx.update('records', values, where: 'local_id = ?', whereArgs: [op.localId]);
      });

  Future<void> markConflict(OutboxOp op, Object? server) => db.transaction((tx) async {
        await tx.update('outbox', {'state': 'conflict'}, where: 'op_id = ?', whereArgs: [op.opId]);
        await tx.update('records', {'state': SyncState.conflict.name, 'conflict': jsonEncode(server)}, where: 'local_id = ?', whereArgs: [op.localId]);
      });

  Future<void> markFailed(OutboxOp op, String message) => db.transaction((tx) async {
        await tx.update('outbox', {'state': 'failed', 'error': message, 'attempts': op.attempts + 1}, where: 'op_id = ?', whereArgs: [op.opId]);
        await tx.update('records', {'state': SyncState.failed.name, 'error': message}, where: 'local_id = ?', whereArgs: [op.localId]);
      });

  Future<void> retryFailed({String? caseId}) async {
    await db.update('outbox', {'state': 'pending', 'error': null}, where: caseId == null ? "state = 'failed'" : "state = 'failed' AND case_id = ?", whereArgs: caseId == null ? null : [caseId]);
    await db.update('records', {'state': SyncState.pending.name, 'error': null}, where: caseId == null ? "state = 'failed'" : "state = 'failed' AND case_id = ?", whereArgs: caseId == null ? null : [caseId]);
  }

  /// Conflict resolution: keep my version → rebase onto the server version and re-queue.
  Future<void> resolveKeepMine(String localId) => db.transaction((tx) async {
        final rec = LocalRecord.fromRow((await tx.query('records', where: 'local_id = ?', whereArgs: [localId])).first);
        final serverVersion = (rec.conflict?['version'] as int?) ?? 0;
        await tx.update('records', {'state': SyncState.pending.name, 'conflict': null, 'base_version': serverVersion, if (rec.conflict?['id'] != null) 'server_id': rec.conflict!['id']},
            where: 'local_id = ?', whereArgs: [localId]);
        await tx.update('outbox', {'state': 'pending', 'op_id': newId()}, where: 'local_id = ?', whereArgs: [localId]);
      });

  /// Conflict resolution: discard my changes and use the server copy.
  Future<void> resolveUseServer(String localId) => db.transaction((tx) async {
        await tx.delete('outbox', where: 'local_id = ?', whereArgs: [localId]);
        await tx.delete('records', where: 'local_id = ?', whereArgs: [localId]);
      });

  /// After a successful pull the snapshot already contains synced edits.
  /// Records still referenced by a queued drawing export are kept so its server id can be resolved.
  Future<void> purgeSynced(String caseId) => db.delete('records',
      where: "case_id = ? AND state = ? AND local_id NOT IN (SELECT drawing_local_id FROM uploads WHERE drawing_local_id IS NOT NULL AND state != 'done')",
      whereArgs: [caseId, SyncState.synced.name]);

  Future<bool> hasUnsyncedWork(String caseId) async {
    final ops = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM outbox WHERE case_id = ?', [caseId])) ?? 0;
    final ups = Sqflite.firstIntValue(await db.rawQuery("SELECT COUNT(*) FROM uploads WHERE case_id = ? AND state != 'done'", [caseId])) ?? 0;
    return ops + ups > 0;
  }

  // ───────── uploads ─────────
  Future<String> queueUpload({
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
    final id = newId();
    // A fix, when given, is the single source of this photo's coordinates.
    if (fix != null) {
      latitude = fix.latitude;
      longitude = fix.longitude;
      gpsAccuracy = fix.accuracyM;
    }
    await db.insert('uploads', {
      'client_id': id, 'case_id': caseId, 'file_path': filePath, 'file_name': fileName, 'mime': mime, 'category': category,
      'caption': caption, 'captured_at': capturedAt?.toUtc().toIso8601String(), 'latitude': latitude, 'longitude': longitude,
      'drawing_local_id': drawingLocalId, 'state': 'pending', 'progress': 0, 'created_at': _now(),
      ...?tag?.toRow(), 'gps_accuracy': gpsAccuracy, 'capture_source': captureSource, 'original_size': originalSize, 'compression': compression,
      if (fix != null) ...{
        'altitude': fix.altitudeM, 'heading': fix.headingDeg, 'location_at': fix.fixTimeKnown ? fix.fixTime.toUtc().toIso8601String() : null, 'location_source': fix.source,
        'is_mock': fix.isMock == null ? null : (fix.isMock! ? 1 : 0),
      },
      if (latitude != null) ...{
        'address': address == null ? null : jsonEncode(address),
        'address_state': address != null ? 'DETECTED' : 'PENDING',
        'geocoded_at': address == null ? null : (geocodedAt ?? DateTime.now()).toUtc().toIso8601String(),
        'geocoder': address == null ? null : geocoder,
      },
    });
    return id;
  }

  Future<List<UploadItem>> uploads({String? caseId, List<String>? states}) async {
    final conds = <String>[if (caseId != null) 'case_id = ?', if (states != null) 'state IN (${List.filled(states.length, '?').join(',')})'];
    final rows = await db.query('uploads', where: conds.isEmpty ? null : conds.join(' AND '), whereArgs: [?caseId, ...?states], orderBy: 'created_at');
    return rows.map(UploadItem.fromRow).toList();
  }

  Future<void> updateUpload(String clientId, Map<String, Object?> values) => db.update('uploads', values, where: 'client_id = ?', whereArgs: [clientId]);
  Future<void> removeUpload(String clientId) => db.delete('uploads', where: 'client_id = ?', whereArgs: [clientId]);

  /// Drops finished uploads once the server snapshot lists them.
  Future<void> purgeDoneUploads(String caseId, Set<String> serverAttachmentIds) async {
    for (final u in await uploads(caseId: caseId, states: ['done'])) {
      if (u.serverId != null && serverAttachmentIds.contains(u.serverId)) await removeUpload(u.clientId);
    }
  }

  // ───────── summary ─────────
  Future<Map<String, int>> counts({String? caseId}) async {
    final w = caseId == null ? '' : ' WHERE case_id = ?';
    final args = caseId == null ? <Object>[] : [caseId];
    final ops = await db.rawQuery('SELECT state, COUNT(*) n FROM outbox$w GROUP BY state', args);
    final ups = await db.rawQuery("SELECT state, COUNT(*) n FROM uploads$w GROUP BY state", args);
    final m = <String, int>{};
    for (final r in ops) {
      m['op_${r['state']}'] = r['n'] as int;
    }
    for (final r in ups) {
      m['upload_${r['state']}'] = r['n'] as int;
    }
    return m;
  }

  Future<void> clearAll() async {
    for (final t in ['kv', 'cases', 'records', 'outbox', 'uploads']) {
      await db.delete(t);
    }
  }

  // ───────── locations (confirmed / corrected / OCR) ─────────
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
    final id = newId();
    await db.insert('locations', {
      'client_id': id, 'case_id': caseId, 'type': type, 'latitude': latitude, 'longitude': longitude,
      'accuracy': fix?.accuracyM, 'altitude': fix?.altitudeM, 'heading': fix?.headingDeg, 'location_at': fix == null || !fix.fixTimeKnown ? null : fix.fixTime.toUtc().toIso8601String(),
      'captured_at': _now(), 'source': source, 'is_mock': fix?.isMock == null ? null : (fix!.isMock! ? 1 : 0),
      'detected_address': detected == null ? null : jsonEncode(detected), 'confirmed_address': confirmed == null ? null : jsonEncode(confirmed),
      'address_state': addressState ?? (confirmed != null ? 'CONFIRMED' : detected != null ? 'DETECTED' : 'PENDING'),
      'geocoder': geocoder, 'geocoded_at': geocodedAt?.toUtc().toIso8601String(), 'remarks': remarks, 'corrects_id': correctsId,
      'attachment_id': attachmentId, 'state': 'pending', 'created_at': _now(),
    });
    return id;
  }

  Future<List<LocalLocation>> locations({String? caseId, List<String>? states}) async {
    final conds = <String>[if (caseId != null) 'case_id = ?', if (states != null) 'state IN (${List.filled(states.length, '?').join(',')})'];
    final rows = await db.query('locations', where: conds.isEmpty ? null : conds.join(' AND '), whereArgs: [?caseId, ...?states], orderBy: 'created_at');
    return rows.map(LocalLocation.fromRow).toList();
  }

  Future<void> updateLocation(String clientId, Map<String, Object?> values) => db.update('locations', values, where: 'client_id = ?', whereArgs: [clientId]);
}

/// A location record kept on the device until the server has it.
class LocalLocation {
  LocalLocation.fromRow(Map<String, Object?> r)
      : clientId = r['client_id'] as String,
        caseId = r['case_id'] as String,
        type = r['type'] as String,
        latitude = (r['latitude'] as num).toDouble(),
        longitude = (r['longitude'] as num).toDouble(),
        accuracy = (r['accuracy'] as num?)?.toDouble(),
        altitude = (r['altitude'] as num?)?.toDouble(),
        heading = (r['heading'] as num?)?.toDouble(),
        locationAt = r['location_at'] as String?,
        capturedAt = r['captured_at'] as String,
        source = r['source'] as String,
        isMock = r['is_mock'] == null ? null : r['is_mock'] == 1,
        detected = cleanAddress(r['detected_address']),
        confirmed = cleanAddress(r['confirmed_address']),
        addressState = r['address_state'] as String,
        geocoder = r['geocoder'] as String?,
        geocodedAt = r['geocoded_at'] as String?,
        remarks = r['remarks'] as String?,
        correctsId = r['corrects_id'] as String?,
        attachmentId = r['attachment_id'] as String?,
        state = r['state'] as String,
        serverId = r['server_id'] as String?,
        error = r['error'] as String?;

  final String clientId, caseId, type, capturedAt, source, addressState, state;
  final double latitude, longitude;
  final double? accuracy, altitude, heading;
  final String? locationAt, geocoder, geocodedAt, remarks, correctsId, attachmentId, serverId, error;
  final bool? isMock;
  final Address? detected, confirmed;

  /// Shape of a server record, so screens treat local and synced points alike.
  Map<String, dynamic> toRecordJson() => {
        'id': serverId, 'clientId': clientId, 'type': type, 'latitude': latitude.toString(), 'longitude': longitude.toString(),
        'accuracyM': accuracy?.toString(), 'altitudeM': altitude?.toString(), 'headingDeg': heading?.toString(), 'locationAt': locationAt,
        'capturedAt': capturedAt, 'source': source, 'isMock': isMock, 'detectedAddress': detected, 'confirmedAddress': confirmed,
        'addressState': addressState, 'geocodedAt': geocodedAt, 'engineerRemarks': remarks, 'correctsId': correctsId, '_local': true, '_state': state, '_error': error,
      };

  Map<String, dynamic> toApi() => {
        'type': type, 'clientId': clientId, 'latitude': latitude, 'longitude': longitude, 'accuracyM': ?accuracy, 'altitudeM': ?altitude, 'headingDeg': ?heading,
        'locationAt': ?locationAt, 'capturedAt': capturedAt, 'locationSource': source, 'isMock': ?isMock, 'detectedAddress': ?detected,
        'confirmedAddress': ?confirmed, 'geocoder': ?geocoder, 'geocodedAt': ?geocodedAt, 'engineerRemarks': ?remarks, 'attachmentId': ?attachmentId,
      };
}
