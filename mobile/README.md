# DPB Field — Flutter engineer app (Android)

Flutter 3.50 · Riverpod 3 · GoRouter · Dio · sqflite · flutter_secure_storage · CustomPainter drawing editor.

## Run against a local backend
```bash
cd mobile
flutter pub get
# Android emulator reaches the host machine at 10.0.2.2
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:3000/api/v1
```
Sign in with a seeded engineer (`engineer1@dpb.local`, password = backend `SEED_DEFAULT_PASSWORD`). Admin accounts are rejected: admins use the web app.

## Build an APK
```bash
# Debug (cleartext HTTP is allowed only for 10.0.2.2 / localhost)
flutter build apk --debug --dart-define=API_BASE_URL=http://10.0.2.2:3000/api/v1

# Release: production API over HTTPS
flutter build apk --release --split-per-abi --dart-define=API_BASE_URL=https://<your-domain>/api/v1
```
Output: `build/app/outputs/flutter-apk/`. Release signing: create a keystore (`keytool -genkey -v -keystore dpb-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias dpb`), add `android/key.properties` (git-ignored) and a `signingConfigs.release` block in `android/app/build.gradle.kts`. Until then, release builds are signed with the debug key and must not be distributed.

## Tests
```bash
flutter analyze
flutter test                          # unit + widget tests
../scripts/mobile-integration.sh      # real sync against the API on a throwaway database
```

## Structure
```
lib/core/        config, theme, ApiClient (token refresh), TokenStore, SQLite (LocalStore,
                 WorkingCase merge), SyncService, providers, shared widgets
lib/features/    auth · dashboard · cases · inspection (forms, measurements) · drawing ·
                 attachments · review (review / preview / submit) · sync · notifications · profile
lib/router.dart  routes + bottom-navigation shell
```

## Look and feel
- Design tokens (blue `#2563EB` primary, teal `#0D9488` accent, slate text) live in `lib/core/theme.dart`.
- Frosted-glass surfaces (`GlassCard`, `GlassBar`, `GlassBackdrop`) are in `lib/core/widgets/glass.dart`. Every page gets the soft gradient backdrop through the page transition, so screens keep transparent scaffolds.
- Fonts are bundled in `assets/fonts/` (Inter, Plus Jakarta Sans, Source Code Pro, all SIL OFL). Nothing is loaded from the internet at runtime.
- The 9-step inspection checklist (`lib/features/cases/case_progress.dart`) drives the progress shown on Home, My Cases and Case Overview. Required sections match the server's submission check.

## Offline model
- `GET /sync/pull` stores each assigned case as a snapshot in SQLite. Screens show the snapshot with unsynced local edits layered on top (`mergeCase`).
- Saving a form writes a local record and queues one outbox operation per record (later edits merge into it). Measurements and drawings created offline use their local UUID as the server `clientId`.
- Sync = push outbox (`POST /sync/push`, idempotent `opId`) → upload queued files (idempotent `clientId`, progress, retry) → pull.
- Version conflicts are never overwritten: the record is marked **conflict** and the engineer chooses *Keep my version* or *Use server version* on the Sync tab.
- Sync runs on demand (Sync now / pull-to-refresh), after adding files, before submission and automatically when connectivity returns. Background sync is out of MVP scope.
- Submission needs a connection: it syncs first, refuses if anything for the case is still unsynced, then calls the server workflow.
