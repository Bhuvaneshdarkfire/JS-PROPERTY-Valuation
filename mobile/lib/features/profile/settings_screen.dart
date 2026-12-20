import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/auth_image.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/form_fields.dart';
import '../../core/widgets/glass.dart';
import '../auth/permissions_screen.dart';

/// Account and app settings, opened from the ⋮ menu on the Profile screen.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = ref.watch(syncCountsProvider).value ?? const {};
    final unsynced = counts.entries.where((e) => e.key != 'upload_done').fold(0, (t, e) => t + e.value);
    Widget tile(IconData icon, String title, String? sub, VoidCallback onTap, {Key? key}) => ListTile(
          key: key,
          leading: IconCircle(icon, size: 40),
          title: Text(title, style: AppText.titleMd),
          subtitle: sub == null ? null : Text(sub, style: AppText.labelMd),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const SectionLabel('Account'),
        GlassCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            tile(Icons.edit_outlined, 'Edit name & phone', null, () => _editProfile(context, ref), key: const ValueKey('settings-edit')),
            const Divider(height: 1),
            tile(Icons.password, 'Change password', null, () => _changePassword(context, ref)),
          ]),
        ),
        const SizedBox(height: 16),
        const SectionLabel('App'),
        GlassCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            tile(Icons.verified_user_outlined, 'App permissions', 'Location, camera, photos, notifications', () => openPermissions(context)),
            const Divider(height: 1),
            tile(Icons.cloud_upload_outlined, 'Uploads', unsynced > 0 ? '$unsynced waiting to send' : 'Everything is sent', () => context.push('/sync')),
            const Divider(height: 1),
            tile(Icons.cleaning_services_outlined, 'Clear cached photos', 'Downloaded images will be fetched again when needed', () async {
              ref.invalidate(attachmentCacheClearer);
              await ref.read(attachmentCacheClearer.future);
              if (context.mounted) showSnack(context, 'Image cache cleared');
            }),
          ]),
        ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          key: const ValueKey('settings-signout'),
          style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
          onPressed: () => confirmSignOut(context, ref),
          icon: const Icon(Icons.logout),
          label: const Text('Sign out'),
        ),
        const SizedBox(height: 16),
        Text('Version ${AppConfig.appVersion}', textAlign: TextAlign.center, style: AppText.labelMd),
      ]),
    );
  }

  Future<void> _editProfile(BuildContext context, WidgetRef ref) async {
    final user = ref.read(authProvider).value!;
    final name = TextEditingController(text: user.fullName), phone = TextEditingController(text: user.phone);
    final form = GlobalKey<FormState>();
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Edit profile'),
        content: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Fields.text(name, 'Full name', required: true, maxLength: 120, caps: TextCapitalization.words),
            Fields.text(phone, 'Phone', keyboard: TextInputType.phone, maxLength: 15, validator: (v) => RegExp(r'^\+?[0-9 -]{7,15}$').hasMatch(v) ? null : 'Invalid phone'),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (!form.currentState!.validate()) return;
              try {
                await ref.read(authProvider.notifier).updateProfile(name.text.trim(), textOf(phone));
                if (c.mounted) Navigator.pop(c);
              } catch (e) {
                if (c.mounted) showSnack(c, e.toString(), error: true);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _changePassword(BuildContext context, WidgetRef ref) async {
    final cur = TextEditingController(), next = TextEditingController(), again = TextEditingController();
    final form = GlobalKey<FormState>();
    final rule = RegExp(r'^(?=.*[a-z])(?=.*[A-Z])(?=.*\d)(?=.*[^A-Za-z0-9]).{8,128}$');
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Change password'),
        content: Form(
          key: form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(controller: cur, obscureText: true, decoration: const InputDecoration(labelText: 'Current password'), validator: (v) => v!.isEmpty ? 'Required' : null),
              const SizedBox(height: 12),
              TextFormField(controller: next, obscureText: true, decoration: const InputDecoration(labelText: 'New password', helperText: '8+ chars, upper, lower, number, symbol', helperMaxLines: 2), validator: (v) => rule.hasMatch(v!) ? null : 'Does not meet the rules'),
              const SizedBox(height: 12),
              TextFormField(controller: again, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm new password'), validator: (v) => v != next.text ? 'Passwords do not match' : null),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (!form.currentState!.validate()) return;
              try {
                await ref.read(authProvider.notifier).changePassword(cur.text, next.text);
                if (c.mounted) {
                  Navigator.pop(c);
                  showSnack(context, 'Password changed');
                }
              } catch (e) {
                if (c.mounted) showSnack(c, e.toString(), error: true);
              }
            },
            child: const Text('Change'),
          ),
        ],
      ),
    );
  }
}

Future<void> confirmSignOut(BuildContext context, WidgetRef ref) async {
  final counts = await ref.read(localStoreProvider).counts();
  final unsynced = counts.entries.where((e) => e.key != 'upload_done').fold(0, (t, e) => t + e.value);
  if (!context.mounted) return;
  final warn = unsynced > 0 ? '\n\nYou have $unsynced unsynced item(s). They stay on this device and will sync when you sign in again as the same user.' : '';
  if (!await confirm(context, 'Sign out?', 'You will need to sign in again to continue.$warn', ok: 'Sign out', destructive: true)) return;
  await ref.read(authProvider.notifier).logout();
}
