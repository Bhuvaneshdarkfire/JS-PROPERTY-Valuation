import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../router.dart';
import '../providers.dart';
import '../theme.dart';
import 'case_alerts.dart';

/// Watches for new alerts while the app is running. In the foreground a pop-up
/// card appears (and the new case is downloaded); in the background a phone
/// notification is shown instead.
class AlertsHost extends ConsumerStatefulWidget {
  const AlertsHost({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<AlertsHost> createState() => _AlertsHostState();
}

class _AlertsHostState extends ConsumerState<AlertsHost> with WidgetsBindingObserver {
  static const _interval = Duration(seconds: 60);
  Timer? _timer;
  bool _checking = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    CaseAlerts.openCase.addListener(_openFromNotification);
    unawaited(CaseAlerts.init().catchError((_) {}));
    _timer = Timer.periodic(_interval, (_) => _check());
    WidgetsBinding.instance.addPostFrameCallback((_) => _openFromNotification());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    CaseAlerts.openCase.removeListener(_openFromNotification);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) _check();
  }

  Future<void> _check() async {
    if (_checking || ref.read(authProvider).value == null || ref.read(isOnlineProvider).value == false) return;
    _checking = true;
    try {
      final news = await CaseAlerts.fetchNew(ref.read(apiClientProvider));
      if (news.isEmpty || !mounted) return;
      ref.invalidate(notificationsProvider);
      // Bring new or changed cases onto the phone straight away.
      unawaited(ref.read(syncControllerProvider.notifier).sync());
      if (_foreground) {
        _popup(news);
      } else {
        for (final n in news) {
          await CaseAlerts.showOnPhone(n);
        }
      }
    } catch (_) {
      // Network trouble: the next check will pick the alerts up.
    } finally {
      _checking = false;
    }
  }

  Future<void> _openCase(String caseId) async {
    try {
      await ref.read(syncControllerProvider.notifier).sync().timeout(const Duration(seconds: 20));
    } catch (_) {}
    rootNavigatorKey.currentContext?.push('/case/$caseId');
  }

  void _openFromNotification() {
    final id = CaseAlerts.openCase.value;
    if (id == null || ref.read(authProvider).value == null) return;
    CaseAlerts.openCase.value = null;
    _openCase(id);
  }

  @override
  Widget build(BuildContext context) => widget.child;

  void _popup(List<Map<String, dynamic>> news) {
    final ctx = rootNavigatorKey.currentContext;
    if (ctx == null) return;
    final n = news.last;
    final assigned = n['type'] == 'CASE_ASSIGNED';
    final caseId = n['caseId'] as String?;
    showGeneralDialog(
      context: ctx,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: const Color(0x8C000000),
      transitionDuration: const Duration(milliseconds: 280),
      transitionBuilder: (_, a, _, child) => SlideTransition(
        position: Tween(begin: const Offset(0, -0.3), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: FadeTransition(opacity: a, child: child),
      ),
      pageBuilder: (dctx, _, _) => SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Material(
              key: const ValueKey('alert-popup'),
              color: AppColors.graphite,
              borderRadius: BorderRadius.circular(22),
              clipBehavior: Clip.antiAlias,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(height: 5, color: AppColors.vermilion),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(color: AppColors.vermilion, borderRadius: BorderRadius.circular(16)),
                      child: Icon(assigned ? Icons.assignment_add : Icons.notifications_active, color: Colors.white, size: 28),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(assigned ? 'NEW CASE FOR YOU' : 'CASE UPDATE', style: const TextStyle(fontSize: 12, letterSpacing: 1.6, fontWeight: FontWeight.w800, color: Color(0xFFF2B040))),
                        const SizedBox(height: 4),
                        Text('${n['title'] ?? ''}', style: AppText.onDarkTitle),
                        const SizedBox(height: 2),
                        Text('${n['body'] ?? ''}', style: AppText.onDarkBody),
                        if (news.length > 1) ...[
                          const SizedBox(height: 6),
                          Text('+ ${news.length - 1} more alert${news.length == 2 ? '' : 's'}', style: AppText.onDarkBody.copyWith(fontWeight: FontWeight.w700)),
                        ],
                      ]),
                    ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
                  child: Row(children: [
                    Expanded(
                      child: TextButton(
                        style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size.fromHeight(48)),
                        onPressed: () {
                          Navigator.pop(dctx);
                          if (news.length > 1) rootNavigatorKey.currentContext?.go('/notifications');
                        },
                        child: Text(news.length > 1 ? 'See all' : 'Later'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        key: const ValueKey('alert-open'),
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                        onPressed: () {
                          Navigator.pop(dctx);
                          if (caseId != null) {
                            _openCase(caseId);
                          } else {
                            rootNavigatorKey.currentContext?.go('/notifications');
                          }
                        },
                        icon: const Icon(Icons.arrow_forward),
                        label: Text(caseId != null ? 'Open case' : 'View'),
                      ),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
