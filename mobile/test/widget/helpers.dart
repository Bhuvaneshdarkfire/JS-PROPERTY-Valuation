import 'package:dpb_field/core/auth/token_store.dart';
import 'package:dpb_field/core/db/app_database.dart';
import 'package:dpb_field/core/db/local_store.dart';
import 'package:dpb_field/core/providers.dart';
import 'package:dpb_field/core/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakeTokens extends TokenStore {
  @override
  Future<String?> get refreshToken async => null;
  @override
  Future<String?> get accessToken async => null;
}

Map<String, dynamic> sampleCase(String id, String ref, String status, {String city = 'Chennai', String title = 'House'}) => {
      'id': id,
      'referenceNo': ref,
      'title': title,
      'status': status,
      'assignedAt': '2026-12-01T10:00:00Z',
      'updatedAt': '2026-12-01T10:00:00Z',
      'availableActions': [],
      'property': {'id': 'p-$id', 'version': 1, 'city': city, 'addressLine1': '1 Main Rd', 'ownerName': 'Owner $ref'},
      'inspection': null,
      'valuation': null,
      'measurements': [],
      'drawings': [],
      'attachments': [],
      'reviewComments': [],
    };

Future<(LocalStore, List<Override>)> testEnv(List<Map<String, dynamic>> cases) async {
  sqfliteFfiInit();
  final db = await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfiNoIsolate, singleInstance: false);
  final store = LocalStore(db);
  for (final c in cases) {
    await store.saveCaseSnapshot(c);
  }
  return (
    store,
    <Override>[
      databaseProvider.overrideWithValue(db),
      tokenStoreProvider.overrideWithValue(FakeTokens()),
      isOnlineProvider.overrideWith((ref) => Stream.value(true)),
    ],
  );
}

Widget wrap(Widget child, List<Override> overrides) => ProviderScope(
      overrides: overrides,
      retry: (_, _) => null,
      child: MaterialApp(theme: buildTheme(), home: child),
    );
