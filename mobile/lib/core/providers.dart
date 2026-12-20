import 'catalog.dart';
import 'location/geo.dart';
import 'location/geocoding.dart';
import 'location/location_service.dart';
import 'location/map_tiles.dart';
import 'location/photo_metadata.dart';
import 'location/photo_stamp.dart';
import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import 'api/api_client.dart';
import 'api/api_exception.dart';
import 'auth/auth_user.dart';
import 'auth/token_store.dart';
import 'db/local_store.dart';
import 'db/working_case.dart';
import 'form_definitions.dart';
import 'sync/sync_service.dart';

/// Overridden in main() with the opened database.
final databaseProvider = Provider<Database>((ref) => throw UnimplementedError('databaseProvider must be overridden'));
final localStoreProvider = Provider<LocalStore>((ref) => LocalStore(ref.watch(databaseProvider)));
final tokenStoreProvider = Provider<TokenStore>((ref) => TokenStore());
final apiClientProvider = Provider<ApiClient>((ref) => ApiClient(ref.watch(tokenStoreProvider)));
final syncServiceProvider = Provider<SyncService>((ref) => SyncService(ref.watch(apiClientProvider), ref.watch(localStoreProvider), geocoder: ref.watch(geocoderProvider)));

// ───────── location services (swap implementations here or in tests) ─────────
final locationServiceProvider = Provider<LocationService>((ref) => const GeolocatorLocationService());
final compassProvider = Provider<CompassService?>((ref) => CompassService());
final geocoderProvider = Provider<ReverseGeocodingService>((ref) => ReusingGeocoder(ServerReverseGeocoder(ref.watch(apiClientProvider))));
final photoMetadataProvider = Provider<PhotoMetadataService>((ref) => const ExifPhotoMetadataService());
final photoStampProvider = Provider<PhotoStampService>((ref) => const PhotoStampService());
final locationRulesProvider = Provider<LocationRules>((ref) => LocationRules.fromJson(ref.watch(formDefsProvider).value?.location));
final mapTilesProvider = Provider<MapTileProvider>((ref) => tileProviderFromConfig(ref.watch(formDefsProvider).value?.maps));
final geocoderConfiguredProvider = Provider<bool>((ref) => ref.watch(formDefsProvider).value?.maps?['geocoderConfigured'] == true);

/// Bumped whenever local data changes so dependent providers reload.
class DataRevision extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final dataRevisionProvider = NotifierProvider<DataRevision, int>(DataRevision.new);

// ───────────────────────── Auth ─────────────────────────

class AuthController extends AsyncNotifier<AuthUser?> {
  ApiClient get _api => ref.read(apiClientProvider);
  LocalStore get _store => ref.read(localStoreProvider);

  @override
  Future<AuthUser?> build() async {
    _api.onSessionExpired = () => state = const AsyncData(null);
    if (await ref.read(tokenStoreProvider).refreshToken == null) return null;
    try {
      final me = await _api.get<Map<String, dynamic>>('/auth/me');
      await _store.putJson('me', me);
      return AuthUser(me);
    } on ApiException catch (e) {
      if (e.isNetwork) {
        // Offline start: trust the cached profile; the API will re-validate on next request.
        final cached = await _store.getJson<Map<String, dynamic>>('me');
        return cached == null ? null : AuthUser(cached);
      }
      await ref.read(tokenStoreProvider).clear();
      return null;
    }
  }

  Future<void> login(String email, String password) async {
    final res = await _api.post<Map<String, dynamic>>('/auth/login', data: {'email': email.trim().toLowerCase(), 'password': password});
    final user = res['user'] as Map<String, dynamic>;
    if (user['role'] != 'ENGINEER') {
      // Revoke the session the server just issued; it must not linger unused.
      try {
        await _api.post('/auth/logout', data: {'refreshToken': res['refreshToken']});
      } on ApiException {
        // best effort
      }
      throw ApiException('This app is for field engineers. Administrators should use the web portal.', code: 'NOT_ENGINEER');
    }
    // A different engineer signing in on this device must not see the previous user's data.
    final previous = await _store.getJson<Map<String, dynamic>>('me');
    if (previous != null && previous['id'] != user['id']) await _store.clearAll();
    await ref.read(tokenStoreProvider).save(res['accessToken'], res['refreshToken']);
    final me = await _api.get<Map<String, dynamic>>('/auth/me');
    await _store.putJson('me', me);
    state = AsyncData(AuthUser(me));
  }

  Future<void> logout({bool clearLocalData = false}) async {
    final rt = await ref.read(tokenStoreProvider).refreshToken;
    if (rt != null) {
      try {
        await _api.post('/auth/logout', data: {'refreshToken': rt});
      } on ApiException {
        // best effort
      }
    }
    await ref.read(tokenStoreProvider).clear();
    if (clearLocalData) await _store.clearAll();
    ref.read(dataRevisionProvider.notifier).bump();
    state = const AsyncData(null);
  }

  Future<void> forgotPassword(String email) => _api.post('/auth/forgot-password', data: {'email': email.trim().toLowerCase()});
  Future<void> resetPassword(String token, String password) => _api.post('/auth/reset-password', data: {'token': token.trim(), 'newPassword': password});

  Future<void> changePassword(String current, String next) async {
    final res = await _api.post<Map<String, dynamic>>('/auth/change-password', data: {'currentPassword': current, 'newPassword': next});
    await ref.read(tokenStoreProvider).save(res['accessToken'], res['refreshToken']);
  }

  Future<void> updateProfile(String fullName, String? phone) async {
    await _api.patch('/users/me', data: {'fullName': fullName, if (phone != null && phone.isNotEmpty) 'phone': phone});
    final me = await _api.get<Map<String, dynamic>>('/auth/me');
    await _store.putJson('me', me);
    state = AsyncData(AuthUser(me));
  }
}

final authProvider = AsyncNotifierProvider<AuthController, AuthUser?>(AuthController.new);

// ───────────────────────── Data ─────────────────────────

final formDefsProvider = FutureProvider<FormDefs>((ref) async {
  ref.watch(dataRevisionProvider);
  final cached = await ref.read(localStoreProvider).getJson<Map<String, dynamic>>('form_definitions');
  if (cached != null) Catalog.adopt(cached['catalog']);
  return cached == null ? FormDefs.fallback : FormDefs(cached);
});

/// Cases kept locally only because of unsynced work after the server stopped listing them.
final revokedCasesProvider = FutureProvider<Set<String>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.read(localStoreProvider).revokedCases();
});

final caseListProvider = FutureProvider<List<WorkingCase>>((ref) async {
  ref.watch(dataRevisionProvider);
  final store = ref.read(localStoreProvider);
  final out = <WorkingCase>[];
  for (final s in await store.allCaseSnapshots()) {
    out.add(mergeCase(s, await store.records(s['id']), await store.uploads(caseId: s['id']), await store.locations(caseId: s['id'])));
  }
  return out;
});

final caseProvider = FutureProvider.family<WorkingCase?, String>((ref, id) async {
  ref.watch(dataRevisionProvider);
  final store = ref.read(localStoreProvider);
  final s = await store.caseSnapshot(id);
  if (s == null) return null;
  return mergeCase(s, await store.records(id), await store.uploads(caseId: id), await store.locations(caseId: id));
});

final syncCountsProvider = FutureProvider<Map<String, int>>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.read(localStoreProvider).counts();
});

final notificationsProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) => ref.read(apiClientProvider).get('/notifications', query: {'limit': 50}));

final isOnlineProvider = StreamProvider<bool>((ref) async* {
  final c = Connectivity();
  bool online(List<ConnectivityResult> r) => r.any((x) => x != ConnectivityResult.none);
  yield online(await c.checkConnectivity());
  yield* c.onConnectivityChanged.map(online);
});

// ───────────────────────── Sync ─────────────────────────

class SyncStatus {
  const SyncStatus({this.running = false, this.stage, this.lastSyncAt, this.lastReport});
  final bool running;
  final String? stage;
  final DateTime? lastSyncAt;
  final SyncReport? lastReport;
}

class SyncController extends Notifier<SyncStatus> {
  @override
  SyncStatus build() {
    unawaited(_loadLast());
    return const SyncStatus();
  }

  Future<void> _loadLast() async {
    final at = await ref.read(localStoreProvider).getJson<String>('last_sync_at');
    if (at != null && ref.mounted) state = SyncStatus(lastSyncAt: DateTime.parse(at), lastReport: state.lastReport, running: state.running);
  }

  Future<SyncReport> sync() async {
    if (state.running) return SyncReport()..error = 'Sync already in progress';
    state = SyncStatus(running: true, stage: 'Starting', lastSyncAt: state.lastSyncAt);
    final report = await ref.read(syncServiceProvider).syncAll(onUploadProgress: ref.read(uploadProgressProvider.notifier).set, onStage: (s) {
      if (ref.mounted) state = SyncStatus(running: true, stage: s, lastSyncAt: state.lastSyncAt);
      ref.read(dataRevisionProvider.notifier).bump();
    });
    final now = report.pulled ? DateTime.now() : state.lastSyncAt;
    if (report.pulled) await ref.read(localStoreProvider).putJson('last_sync_at', now!.toIso8601String());
    // New assignments usually come with notifications; refresh the unread badge.
    if (report.pulled && ref.mounted) ref.invalidate(notificationsProvider);
    if (ref.mounted) state = SyncStatus(lastSyncAt: now, lastReport: report);
    ref.read(dataRevisionProvider.notifier).bump();
    return report;
  }
}

/// Live upload progress by upload client id (0..1), for progress bars.
class UploadProgress extends Notifier<Map<String, double>> {
  @override
  Map<String, double> build() => const {};
  void set(String id, double p) => state = {...state, id: p};
}

final uploadProgressProvider = NotifierProvider<UploadProgress, Map<String, double>>(UploadProgress.new);

final syncControllerProvider = NotifierProvider<SyncController, SyncStatus>(SyncController.new);
