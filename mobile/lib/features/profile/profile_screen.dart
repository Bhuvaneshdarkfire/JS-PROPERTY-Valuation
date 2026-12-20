import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/glass.dart';
import '../cases/case_stats.dart';
import 'settings_screen.dart';

/// Basic profile details and this month's work. Account and app options live
/// in Settings (⋮ menu).
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).value;
    final profile = user?.engineerProfile;
    final cases = ref.watch(caseListProvider).value ?? const [];
    final stats = CaseStats(cases, DateTime.now());
    final types = stats.byType();
    final month = DateTime.now();
    const monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        actions: [
          PopupMenuButton<String>(
            key: const ValueKey('profile-menu'),
            tooltip: 'More',
            icon: const Icon(Icons.more_vert),
            onSelected: (v) => v == 'settings' ? context.push('/settings') : confirmSignOut(context, ref),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'settings', child: ListTile(leading: Icon(Icons.settings_outlined), title: Text('Settings'), contentPadding: EdgeInsets.zero)),
              PopupMenuItem(value: 'signout', child: ListTile(leading: Icon(Icons.logout), title: Text('Sign out'), contentPadding: EdgeInsets.zero)),
            ],
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        GlassCard(
          tint: AppColors.graphite,
          borderColor: AppColors.graphite,
          child: Row(children: [
            CircleAvatar(radius: 32, backgroundColor: AppColors.vermilion, child: Text(user?.initials ?? '', style: const TextStyle(fontFamily: AppFonts.display, color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800))),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(user?.fullName ?? '', style: AppText.onDarkTitle),
                if (profile?['designation'] != null) Text('${profile!['designation']}', style: AppText.onDarkBody),
                Text(user?.email ?? '', style: AppText.onDarkBody),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        SectionLabel('${monthNames[month.month - 1]} ${month.year}'),
        GlassCard(
          key: const ValueKey('profile-month'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const IconCircle(Icons.task_alt_rounded, bg: AppColors.vermilionTint, fg: AppColors.vermilion),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${stats.sentThisMonth}', style: const TextStyle(fontFamily: AppFonts.display, fontSize: 30, fontWeight: FontWeight.w800, color: AppColors.graphite, height: 1.1)),
                  const Text('Cases completed this month', style: AppText.labelMd),
                ]),
              ),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              _MiniStat('${stats.approvedThisMonth}', 'Approved', AppColors.success),
              _MiniStat('${stats.assignedThisMonth}', 'Assigned', AppColors.graphite),
              _MiniStat('${stats.toDo + stats.working + stats.fixNeeded}', 'Open now', AppColors.warning),
            ]),
          ]),
        ),
        const SizedBox(height: 16),
        const SectionLabel('By case type'),
        GlassCard(
          key: const ValueKey('profile-types'),
          child: types.isEmpty
              ? const Text('No cases on this phone yet.', style: AppText.labelMd)
              : Column(children: [
                  for (final t in types) ...[
                    Row(children: [
                      Container(width: 10, height: 10, decoration: BoxDecoration(color: Color(t.color), shape: BoxShape.circle)),
                      const SizedBox(width: 8),
                      Expanded(child: Text(t.name, style: AppText.titleMd)),
                      Text('${t.total} case${t.total == 1 ? '' : 's'}', style: AppText.labelLg),
                    ]),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(value: t.total == 0 ? 0 : t.done / t.total, minHeight: 6, color: Color(t.color), backgroundColor: AppColors.sand),
                    ),
                    const SizedBox(height: 4),
                    Align(alignment: Alignment.centerLeft, child: Text('${t.done} completed · ${t.doneThisMonth} this month', style: AppText.labelMd)),
                    if (t != types.last) const SizedBox(height: 14),
                  ],
                ]),
        ),
        const SizedBox(height: 16),
        const SectionLabel('Basic details'),
        SectionCard(child: Column(children: [
          InfoRow('Employee code', profile?['employeeCode']),
          InfoRow('Designation', profile?['designation']),
          InfoRow('Qualification', profile?['qualification']),
          InfoRow('Licence no.', profile?['licenseNumber']),
          InfoRow('Region', profile?['region']),
          InfoRow('Phone', user?.phone),
          InfoRow('Email', user?.email),
          InfoRow('Organisation', user?.organizationName),
          InfoRow('Joined', fmtDate(profile?['joinedOn'])),
        ])),
        const SizedBox(height: 8),
        const Text('Counts are from the cases saved on this phone.', textAlign: TextAlign.center, style: AppText.labelMd),
      ]),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat(this.value, this.label, this.color);
  final String value, label;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(color: AppColors.sandLight, borderRadius: BorderRadius.circular(12)),
          child: Column(children: [
            Text(value, style: TextStyle(fontFamily: AppFonts.display, fontSize: 20, fontWeight: FontWeight.w800, color: color)),
            Text(label, style: AppText.labelMd),
          ]),
        ),
      );
}
