import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workmanager/workmanager.dart';

import '../api/api_client.dart';
import '../auth/token_store.dart';

/// New-case alerts without any push service (no Firebase): the app asks the
/// API for new notifications — every minute while open, and about every
/// 15 minutes in the background through Android WorkManager — and shows a
/// phone notification for each one it has not announced yet.
class CaseAlerts {
  CaseAlerts._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static const _store = FlutterSecureStorage();
  static const _seenKey = 'alerts_announced_until';
  static const _task = 'js-case-alerts';
  static const _channel = AndroidNotificationDetails(
    'case_alerts',
    'Case alerts',
    channelDescription: 'New cases assigned to you and office updates',
    importance: Importance.high,
    priority: Priority.high,
    color: Color(0xFFD03B24),
    icon: 'ic_stat_alert',
  );

  /// Case id from a tapped phone notification; the app opens that case.
  static final openCase = ValueNotifier<String?>(null);

  static bool _ready = false;

  static Future<void> init({bool background = false}) async {
    if (_ready || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_alert')),
      onDidReceiveNotificationResponse: (r) => openCase.value = r.payload,
    );
    _ready = true;
    if (background) return;
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) openCase.value = launch!.notificationResponse?.payload;
    await Workmanager().initialize(alertsBackgroundTask);
    await Workmanager().registerPeriodicTask(
      _task,
      _task,
      frequency: const Duration(minutes: 15),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  }

  /// Notifications created since the last check that are still unread. The
  /// first check after install only sets the starting point, so old alerts
  /// are not replayed.
  static Future<List<Map<String, dynamic>>> fetchNew(ApiClient api) async {
    final res = await api.get('/notifications', query: {'limit': 20});
    final items = (res['data'] as List).cast<Map<String, dynamic>>();
    if (items.isEmpty) return const [];
    final newest = items.map((n) => '${n['createdAt']}').reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
    final seen = await _store.read(key: _seenKey);
    if (seen == null || newest.compareTo(seen) > 0) await _store.write(key: _seenKey, value: newest);
    if (seen == null) return const [];
    return items.where((n) => n['readAt'] == null && '${n['createdAt']}'.compareTo(seen) > 0).toList()
      ..sort((a, b) => '${a['createdAt']}'.compareTo('${b['createdAt']}'));
  }

  static Future<void> showOnPhone(Map<String, dynamic> n) async {
    if (!_ready) return;
    await _plugin.show(
      id: '${n['id']}'.hashCode & 0x7fffffff,
      title: '${n['title'] ?? 'Case update'}',
      body: '${n['body'] ?? ''}',
      notificationDetails: const NotificationDetails(android: _channel),
      payload: n['caseId'] as String?,
    );
  }

  /// Forget the starting point (on sign-out) so the next user starts fresh.
  static Future<void> reset() => _store.delete(key: _seenKey);
}

@pragma('vm:entry-point')
void alertsBackgroundTask() {
  Workmanager().executeTask((_, _) async {
    try {
      final tokens = TokenStore();
      if (await tokens.accessToken == null) return true;
      await CaseAlerts.init(background: true);
      for (final n in await CaseAlerts.fetchNew(ApiClient(tokens))) {
        await CaseAlerts.showOnPhone(n);
      }
    } catch (_) {
      // Offline or signed out: try again on the next run.
    }
    return true;
  });
}
