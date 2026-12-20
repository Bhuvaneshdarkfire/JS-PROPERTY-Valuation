import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/providers.dart';
import 'core/theme.dart';
import 'core/widgets/glass.dart';
import 'features/attachments/documents_screen.dart';
import 'features/location/property_location_screen.dart';
import 'features/attachments/photos_screen.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/permissions_screen.dart';
import 'features/auth/splash_screen.dart';
import 'features/cases/case_detail_screen.dart';
import 'features/cases/case_list_screen.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/drawing/drawing_editor_screen.dart';
import 'features/drawing/drawings_list_screen.dart';
import 'features/inspection/measurements_screen.dart';
import 'features/inspection/owner_form_screen.dart';
import 'features/inspection/property_form_screen.dart';
import 'features/inspection/site_inspection_screen.dart';
import 'features/inspection/valuation_form_screen.dart';
import 'features/notifications/notifications_screen.dart';
import 'features/profile/profile_screen.dart';
import 'features/profile/settings_screen.dart';
import 'features/review/report_preview_screen.dart';
import 'features/review/review_screen.dart';
import 'features/review/submit_screen.dart';
import 'features/sync/sync_screen.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

/// Minimum time the splash screen stays visible on app start.
const splashMinDuration = Duration(milliseconds: 2500);

final routerProvider = Provider<GoRouter>((ref) {
  // Re-run redirects whenever auth state changes.
  final authChanges = ValueNotifier<int>(0);
  ref.listen(authProvider, (_, _) => authChanges.value++);
  // Keep the brand splash on screen for a moment, even when the session restores instantly.
  var splashShown = false;
  final splashTimer = Timer(splashMinDuration, () {
    splashShown = true;
    authChanges.value++;
  });
  ref.onDispose(() {
    splashTimer.cancel();
    authChanges.dispose();
  });

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/splash',
    refreshListenable: authChanges,
    redirect: (context, state) {
      final auth = ref.read(authProvider);
      final loc = state.matchedLocation;
      final public = loc == '/login' || loc == '/forgot-password';
      if (auth.isLoading && !auth.hasValue) return loc == '/splash' ? null : '/splash';
      if (loc == '/splash' && !splashShown) return null;
      final loggedIn = auth.value != null;
      if (!loggedIn) return public ? null : '/login';
      if (public || loc == '/splash') return '/cases';
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/forgot-password', builder: (_, _) => const ForgotPasswordScreen()),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => _HomeShell(shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/cases', builder: (_, s) => CaseListScreen(initialStatus: s.uri.queryParameters['status']))]),
          StatefulShellBranch(routes: [GoRoute(path: '/dashboard', builder: (_, _) => const DashboardScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/notifications', builder: (_, _) => const NotificationsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/profile', builder: (_, _) => const ProfileScreen())]),
        ],
      ),
      GoRoute(path: '/sync', parentNavigatorKey: rootNavigatorKey, builder: (_, _) => const SyncScreen()),
      GoRoute(path: '/settings', parentNavigatorKey: rootNavigatorKey, builder: (_, _) => const SettingsScreen()),
      GoRoute(path: '/sync/conflict/:localId', parentNavigatorKey: rootNavigatorKey, builder: (_, s) => ConflictScreen(Uri.decodeComponent(s.pathParameters['localId']!))),
      GoRoute(
        path: '/case/:id',
        parentNavigatorKey: rootNavigatorKey,
        builder: (_, s) => CaseDetailScreen(s.pathParameters['id']!),
        routes: [
          GoRoute(path: 'property', builder: (_, s) => PropertyFormScreen(s.pathParameters['id']!)),
          GoRoute(path: 'owner', builder: (_, s) => OwnerFormScreen(s.pathParameters['id']!)),
          GoRoute(path: 'inspection', builder: (_, s) => SiteInspectionScreen(s.pathParameters['id']!)),
          GoRoute(path: 'valuation', builder: (_, s) => ValuationFormScreen(s.pathParameters['id']!)),
          GoRoute(path: 'measurements', builder: (_, s) => MeasurementsScreen(s.pathParameters['id']!)),
          GoRoute(path: 'drawings', builder: (_, s) => DrawingsListScreen(s.pathParameters['id']!)),
          GoRoute(path: 'drawings/:did', builder: (_, s) => DrawingEditorScreen(s.pathParameters['id']!, s.pathParameters['did']!)),
          GoRoute(path: 'photos', builder: (_, s) => PhotosScreen(s.pathParameters['id']!)),
          GoRoute(path: 'location', builder: (_, s) => PropertyLocationScreen(s.pathParameters['id']!)),
          GoRoute(path: 'documents', builder: (_, s) => DocumentsScreen(s.pathParameters['id']!)),
          GoRoute(path: 'review', builder: (_, s) => ReviewScreen(s.pathParameters['id']!)),
          GoRoute(path: 'preview', builder: (_, s) => ReportPreviewScreen(s.pathParameters['id']!)),
          GoRoute(path: 'submit', builder: (_, s) => SubmitScreen(s.pathParameters['id']!)),
        ],
      ),
    ],
  );
});

class _HomeShell extends ConsumerWidget {
  const _HomeShell(this.shell);
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = ref.watch(syncCountsProvider).value ?? const {};
    final pending = counts.entries.where((e) => e.key != 'upload_done').fold(0, (t, e) => t + e.value);
    final online = ref.watch(isOnlineProvider).value ?? true;
    final unread = online ? (ref.watch(notificationsProvider).value?['unreadCount'] as int? ?? 0) : 0;
    const items = [
      (Icons.folder_open_outlined, Icons.folder_open, 'Cases'),
      (Icons.space_dashboard_outlined, Icons.space_dashboard, 'Dashboard'),
      (Icons.notifications_none, Icons.notifications, 'Alerts'),
      (Icons.person_outline, Icons.person, 'Profile'),
    ];
    return Scaffold(
      body: PermissionGate(child: shell),
      bottomNavigationBar: GlassBar(
        top: true,
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
        child: SafeArea(
          top: false,
          child: Row(children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: _NavItem(
                  icon: items[i].$1,
                  selectedIcon: items[i].$2,
                  label: items[i].$3,
                  selected: shell.currentIndex == i,
                  badge: i == 1 ? pending : (i == 2 ? unread : 0),
                  onTap: () => shell.goBranch(i, initialLocation: i == shell.currentIndex),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.icon, required this.selectedIcon, required this.label, required this.selected, required this.badge, required this.onTap});
  final IconData icon, selectedIcon;
  final String label;
  final bool selected;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.vermilion : AppColors.charcoal;
    return Semantics(
      selected: selected,
      button: true,
      label: badge > 0 ? '$label, $badge' : label,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: const Cubic(0.2, 0, 0, 1),
          constraints: const BoxConstraints(minHeight: 56),
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(color: selected ? AppColors.vermilionTint : Colors.transparent, borderRadius: BorderRadius.circular(14)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Badge(isLabelVisible: badge > 0, label: Text('$badge'), backgroundColor: AppColors.vermilion, child: Icon(selected ? selectedIcon : icon, color: fg, size: 26)),
            const SizedBox(height: 2),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: selected ? FontWeight.w800 : FontWeight.w600, color: fg)),
          ]),
        ),
      ),
    );
  }
}
