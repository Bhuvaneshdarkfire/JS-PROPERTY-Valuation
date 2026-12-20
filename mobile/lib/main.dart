import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/catalog.dart';
import 'core/config.dart';
import 'core/db/app_database.dart';
import 'core/notify/alerts_host.dart';
import 'core/notify/case_alerts.dart';
import 'core/providers.dart';
import 'core/theme.dart';
import 'router.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Bundled fonts are SIL Open Font License; list them on the licences page.
  LicenseRegistry.addLicense(() async* {
    for (final (pkg, file) in [('Inter', 'OFL-Inter.txt'), ('Plus Jakarta Sans', 'OFL-PlusJakartaSans.txt'), ('Source Code Pro', 'OFL-SourceCodePro.txt')]) {
      yield LicenseEntryWithLineBreaks([pkg], await rootBundle.loadString('assets/fonts/$file'));
    }
  });
  Catalog.loadJson(await rootBundle.loadString('assets/catalog/catalog.json'));
  final db = await AppDatabase.open();
  runApp(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    // Surface failures to the UI instead of silently retrying providers.
    retry: (_, _) => null,
    child: const DpbFieldApp(),
  ));
}

class DpbFieldApp extends ConsumerWidget {
  const DpbFieldApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Sync automatically when connectivity returns and there is queued work.
    ref.listen<AsyncValue<bool>>(isOnlineProvider, (prev, next) async {
      final wasOffline = prev?.value == false;
      if (!wasOffline || next.value != true || ref.read(authProvider).value == null) return;
      final counts = await ref.read(localStoreProvider).counts();
      if ((counts['op_pending'] ?? 0) + (counts['upload_pending'] ?? 0) > 0) {
        ref.read(syncControllerProvider.notifier).sync();
      }
    });
    // Signing out clears the alert starting point for the next user.
    ref.listen(authProvider, (prev, next) {
      if (prev?.value != null && next.value == null && !next.isLoading) CaseAlerts.reset();
    });
    return MaterialApp.router(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      routerConfig: ref.watch(routerProvider),
      builder: (_, child) => AlertsHost(child: child!),
    );
  }
}
