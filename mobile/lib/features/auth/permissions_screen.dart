import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/permissions.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/glass.dart';

class _Item {
  const _Item(this.perm, this.icon, this.title, this.why, {this.required = true});
  final AppPermission perm;
  final IconData icon;
  final String title, why;
  final bool required;
}

const _items = [
  _Item(AppPermission.location, Icons.location_on_outlined, 'Location (GPS)', 'Finds the property spot. Only while the app is open.'),
  _Item(AppPermission.camera, Icons.photo_camera_outlined, 'Camera', 'Takes stamped site photos.'),
  _Item(AppPermission.mediaLocation, Icons.photo_library_outlined, 'Photo Gallery', 'Reads place & time of photos you add from phone.', required: false),
  _Item(AppPermission.notifications, Icons.notifications_active_outlined, 'Notifications', 'Tells you when a new case is assigned.', required: false),
];

/// Asks for every permission the field app needs, one system dialog at a time.
class PermissionsScreen extends ConsumerStatefulWidget {
  const PermissionsScreen({super.key});
  @override
  ConsumerState<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends ConsumerState<PermissionsScreen> with WidgetsBindingObserver {
  final _state = <AppPermission, PermState>{};
  bool? _gpsOn;
  bool _busy = false;

  AppPermissions get _p => ref.read(appPermissionsProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from system Settings: re-read the real state.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && !_busy) _refresh();
  }

  Future<void> _refresh() async {
    for (final i in _items) {
      _state[i.perm] = await _p.status(i.perm);
    }
    _gpsOn = await _p.locationServiceOn();
    if (mounted) setState(() {});
  }

  Future<void> _ask(AppPermission perm) async {
    final s = _state[perm];
    if (s == PermState.blocked || s == PermState.approximate) {
      await _p.openAppSettings();
      return;
    }
    setState(() => _busy = true);
    try {
      _state[perm] = await _p.request(perm);
    } finally {
      _busy = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _allowAll() async {
    setState(() => _busy = true);
    try {
      // Sequential on purpose: Android rejects a second dialog while one is open.
      for (final i in _items) {
        if (_state[i.perm] == PermState.denied) _state[i.perm] = await _p.request(i.perm);
        if (mounted) setState(() {});
      }
      _gpsOn = await _p.locationServiceOn();
    } finally {
      _busy = false;
      if (mounted) setState(() {});
    }
  }

  bool get _allRequiredOk => _items.where((i) => i.required).every((i) => _state[i.perm]?.ok ?? false) && _gpsOn == true;

  @override
  Widget build(BuildContext context) {
    final loaded = _state.length == _items.length;
    final top = MediaQuery.paddingOf(context).top;
    final okCount = _items.where((i) => _state[i.perm]?.ok ?? false).length + (_gpsOn == true ? 1 : 0);
    return Scaffold(
      body: !loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: EdgeInsets.zero, children: [
              Container(
                color: AppColors.graphite,
                padding: EdgeInsets.fromLTRB(20, top + 20, 20, 24),
                child: Row(children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(color: AppColors.vermilion, borderRadius: BorderRadius.circular(16)),
                    child: const Icon(Icons.fact_check_outlined, color: Colors.white, size: 30),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Ready for Site Visit?', style: TextStyle(fontFamily: AppFonts.display, fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
                      const SizedBox(height: 4),
                      Text('Turn on these items to start work · $okCount of ${_items.length + 1} ready', style: AppText.onDarkBody),
                    ]),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Column(children: [
                  for (final i in _items) _card(i),
                  _gpsCard(),
                  const SizedBox(height: 12),
                  const Text('You can change these later in phone Settings.', textAlign: TextAlign.center, style: AppText.bodyMd),
                ]),
              ),
            ]),
      bottomNavigationBar: !loaded
          ? null
          : StickyActionBar(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (!_allRequiredOk) ...[
                  FilledButton.icon(key: const ValueKey('perm-allow-all'), onPressed: _busy ? null : _allowAll, icon: const Icon(Icons.verified_user_outlined), label: const Text('Allow all')),
                  const SizedBox(height: 6),
                ],
                _allRequiredOk
                    ? FilledButton(
                        key: const ValueKey('perm-continue'),
                        onPressed: () => Navigator.of(context).pop(true),
                        child: const Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: Text('Start My Day', overflow: TextOverflow.ellipsis)), SizedBox(width: 8), Icon(Icons.arrow_forward_rounded)]),
                      )
                    : TextButton(key: const ValueKey('perm-later'), onPressed: () => Navigator.of(context).pop(false), child: const Text('Not now')),
              ]),
            ),
    );
  }

  Widget _status(PermState? s) => switch (s) {
        PermState.granted || PermState.notApplicable => const Pill('Allowed ✓', bg: AppColors.success, fg: Colors.white),
        PermState.approximate => const Pill('Approximate only', icon: Icons.warning_amber, bg: AppColors.warningContainer, fg: AppColors.onWarningContainer),
        PermState.blocked => const Pill('Blocked', icon: Icons.block, bg: AppColors.errorContainer, fg: AppColors.onErrorContainer),
        _ => const Pill('Not allowed', bg: AppColors.sand, fg: AppColors.charcoal),
      };

  Widget _row({Key? key, required IconData icon, required String title, required String why, required Widget status, String? action, VoidCallback? onAction, String? warning, bool ok = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: GlassCard(
          key: key,
          borderColor: ok ? AppColors.success.withValues(alpha: 0.35) : null,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              IconCircle(icon, size: 52, bg: ok ? AppColors.successContainer : AppColors.vermilionTint, fg: ok ? AppColors.success : AppColors.vermilion),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: AppText.titleLg),
                  const SizedBox(height: 2),
                  Text(why, style: AppText.bodyMd),
                  const SizedBox(height: 8),
                  status,
                ]),
              ),
            ]),
            if (warning != null) ...[const SizedBox(height: 10), AlertBanner(icon: Icons.block, text: warning, tone: Tone.danger)],
            if (action != null) ...[
              const SizedBox(height: 12),
              FilledButton(onPressed: onAction, child: Text(action)),
            ],
          ]),
        ),
      );

  Widget _card(_Item i) {
    final s = _state[i.perm];
    final action = switch (s) {
      PermState.blocked => 'Open Settings',
      PermState.approximate => 'Allow precise',
      PermState.denied => 'Allow',
      _ => null,
    };
    return _row(
      key: ValueKey('perm-${i.perm.name}'),
      icon: i.icon,
      title: i.title + (i.required ? '' : ' (optional)'),
      why: i.why,
      status: _status(s),
      ok: s?.ok ?? false,
      action: action,
      onAction: _busy ? null : () => _ask(i.perm),
      warning: s == PermState.blocked ? 'Blocked earlier — turn it on in phone Settings › Permissions.' : null,
    );
  }

  Widget _gpsCard() => _row(
        key: const ValueKey('perm-gps'),
        icon: Icons.gps_fixed,
        title: 'GPS switched on',
        why: 'Phone location must be on to find the spot.',
        ok: _gpsOn == true,
        status: _gpsOn == true ? const Pill('ON ✓', bg: AppColors.success, fg: Colors.white) : const Pill('Off', bg: AppColors.errorContainer, fg: AppColors.onErrorContainer),
        action: _gpsOn == true ? null : 'Turn on location',
        onAction: _p.openLocationSettings,
      );
}

/// Shows the permissions screen once per app session when a required permission is missing.
class PermissionGate extends ConsumerStatefulWidget {
  const PermissionGate({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<PermissionGate> createState() => _PermissionGateState();
}

class _PermissionGateState extends ConsumerState<PermissionGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  Future<void> _check() async {
    if (ref.read(permissionsPromptedProvider)) return;
    ref.read(permissionsPromptedProvider.notifier).mark();
    final p = ref.read(appPermissionsProvider);
    final needed = [
      for (final perm in [AppPermission.location, AppPermission.camera]) await p.status(perm),
    ].any((s) => !s.ok) || !await p.locationServiceOn();
    if (needed && mounted) await openPermissions(context);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Future<void> openPermissions(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const PermissionsScreen()));
