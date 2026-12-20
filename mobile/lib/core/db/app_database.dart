import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Local SQLite schema for offline work.
///
/// - `kv`        small cached values (form definitions, user profile)
/// - `cases`     last downloaded server snapshot of each assigned case (full detail JSON)
/// - `records`   local edits to property / inspection / valuation / measurement / drawing
/// - `outbox`    queued sync operations (one pending op per record at most)
/// - `uploads`   queued photo/document uploads
class AppDatabase {
  /// v2 (app 1.2.0): photo classification / capture metadata on queued uploads.
  /// v3 (app 1.3.0): full GPS fix + address on queued photos; `locations` (confirmed/corrected points).
  static const version = 3;

  static Future<Database> open({String? path, DatabaseFactory? factory, bool singleInstance = true}) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await f.getDatabasesPath(), 'dpb_field.db');
    return f.openDatabase(dbPath, options: OpenDatabaseOptions(singleInstance: singleInstance, version: version, onCreate: _create, onUpgrade: _upgrade, onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON')));
  }

  static Future<void> _create(Database db, int _) async {
    final b = db.batch();
    b.execute('CREATE TABLE kv (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    b.execute('''CREATE TABLE cases (
      id TEXT PRIMARY KEY, data TEXT NOT NULL, status TEXT NOT NULL, reference_no TEXT NOT NULL,
      updated_at TEXT, synced_at TEXT NOT NULL)''');
    b.execute('''CREATE TABLE records (
      local_id TEXT PRIMARY KEY, case_id TEXT NOT NULL, entity TEXT NOT NULL, server_id TEXT,
      base_version INTEGER NOT NULL DEFAULT 0, data TEXT NOT NULL, state TEXT NOT NULL,
      conflict TEXT, error TEXT, deleted INTEGER NOT NULL DEFAULT 0, updated_at TEXT NOT NULL)''');
    b.execute('CREATE INDEX idx_records_case ON records(case_id, entity)');
    b.execute('''CREATE TABLE outbox (
      seq INTEGER PRIMARY KEY AUTOINCREMENT, op_id TEXT NOT NULL UNIQUE, case_id TEXT NOT NULL,
      entity TEXT NOT NULL, action TEXT NOT NULL, local_id TEXT NOT NULL, state TEXT NOT NULL,
      error TEXT, attempts INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL)''');
    b.execute('CREATE INDEX idx_outbox_local ON outbox(local_id)');
    b.execute('''CREATE TABLE uploads (
      client_id TEXT PRIMARY KEY, case_id TEXT NOT NULL, file_path TEXT NOT NULL, file_name TEXT NOT NULL,
      mime TEXT NOT NULL, category TEXT NOT NULL, caption TEXT, captured_at TEXT, latitude REAL, longitude REAL,
      drawing_local_id TEXT, state TEXT NOT NULL, progress REAL NOT NULL DEFAULT 0, error TEXT,
      server_id TEXT, created_at TEXT NOT NULL)''');
    for (final c in uploadColumnsV2) {
      b.execute('ALTER TABLE uploads ADD COLUMN $c');
    }
    for (final c in uploadColumnsV3) {
      b.execute('ALTER TABLE uploads ADD COLUMN $c');
    }
    b.execute('CREATE INDEX idx_uploads_case ON uploads(case_id)');
    b.execute(locationsTable);
    b.execute('CREATE INDEX idx_locations_case ON locations(case_id)');
    await b.commit(noResult: true);
  }

  static const uploadColumnsV2 = [
    'photo_category TEXT', 'photo_subcategory TEXT', 'floor TEXT', 'room TEXT', 'gps_accuracy REAL',
    'capture_source TEXT', 'original_size INTEGER', 'compression TEXT', 'sort_order INTEGER NOT NULL DEFAULT 0',
  ];

  static const uploadColumnsV3 = [
    'altitude REAL', 'heading REAL', 'location_at TEXT', 'location_source TEXT', 'is_mock INTEGER',
    'address TEXT', 'address_state TEXT', 'geocoded_at TEXT', 'geocoder TEXT',
  ];

  /// Engineer-confirmed / manually corrected / OCR locations waiting for (or after) sync.
  static const locationsTable = '''CREATE TABLE locations (
      client_id TEXT PRIMARY KEY, case_id TEXT NOT NULL, type TEXT NOT NULL, latitude REAL NOT NULL, longitude REAL NOT NULL,
      accuracy REAL, altitude REAL, heading REAL, location_at TEXT, captured_at TEXT NOT NULL, source TEXT NOT NULL, is_mock INTEGER,
      detected_address TEXT, confirmed_address TEXT, address_state TEXT NOT NULL, geocoder TEXT, geocoded_at TEXT, remarks TEXT,
      corrects_id TEXT, attachment_id TEXT, state TEXT NOT NULL, server_id TEXT, error TEXT, created_at TEXT NOT NULL)''';

  /// Additive upgrades only: queued work from older versions is kept intact.
  static Future<void> _upgrade(Database db, int from, int to) async {
    if (from < 2) {
      for (final c in uploadColumnsV2) {
        await db.execute('ALTER TABLE uploads ADD COLUMN $c');
      }
    }
    if (from < 3) {
      for (final c in uploadColumnsV3) {
        await db.execute('ALTER TABLE uploads ADD COLUMN $c');
      }
      await db.execute(locationsTable);
      await db.execute('CREATE INDEX idx_locations_case ON locations(case_id)');
    }
  }
}
