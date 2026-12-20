import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/working_case.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/glass.dart';
import '../cases/case_stats.dart';
import '../cases/cases_home_header.dart';

/// Work overview: status counts, quick actions, due dates, uploads, and work
/// by case type and bank. Everything is counted from cases on this phone.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(caseListProvider);
    final all = async.value ?? const <WorkingCase>[];
    final stats = CaseStats(all, DateTime.now());
    final counts = ref.watch(syncCountsProvider).value ?? const {};
    final waiting = (counts['op_pending'] ?? 0) + (counts['upload_pending'] ?? 0) + (counts['upload_uploading'] ?? 0);
    final failed = (counts['op_failed'] ?? 0) + (counts['upload_failed'] ?? 0);
    final conflicts = counts['op_conflict'] ?? 0;
    final cont = continueCase(all);
    final corrections = all.where((c) => c.status == 'CORRECTION_REQUIRED').toList();
    final today = DateUtils.dateOnly(DateTime.now());
    final due = all.where((c) => c.editable && parseDate(c.snapshot['dueDate']) != null && !parseDate(c.snapshot['dueDate'])!.isAfter(today.add(const Duration(days: 3)))).toList()
      ..sort((a, b) => parseDate(a.snapshot['dueDate'])!.compareTo(parseDate(b.snapshot['dueDate'])!));
    void openStatus(String? s) => context.go(s == null ? '/cases' : '/cases?status=$s');

    return Scaffold(
      body: Column(children: [
        const CasesHero(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => syncNow(context, ref),
            child: async.isLoading && !async.hasValue
                ? const SkeletonList()
                : ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [
                    const SectionLabel('Quick actions'),
                    Row(children: [
                      _QuickAction(Icons.play_arrow_rounded, 'Continue', cont == null ? null : () => context.push('/case/${cont.id}'), key: const ValueKey('qa-continue')),
                      _QuickAction(Icons.build_circle_outlined, 'Fix needed', corrections.isEmpty ? null : () => openStatus('CORRECTION_REQUIRED'), badge: corrections.length),
                      _QuickAction(Icons.cloud_upload_outlined, 'Uploads', () => context.push('/sync'), badge: waiting + failed + conflicts, key: const ValueKey('qa-uploads')),
                      _QuickAction(Icons.sync_rounded, 'Send now', () => syncNow(context, ref)),
                    ]),
                    if (corrections.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      CorrectionAlert(corrections, onShowAll: () => openStatus('CORRECTION_REQUIRED')),
                    ],
                    const SizedBox(height: 18),
                    SectionLabel('My cases', trailing: Text('${stats.total} total', style: AppText.labelMd)),
                    GridView.count(
                      crossAxisCount: 3,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.9,
                      children: [
                        _StatTile('To do', stats.toDo, Icons.inbox_outlined, AppColors.vermilion, () => openStatus('ASSIGNED')),
                        _StatTile('Working', stats.working, Icons.edit_note_rounded, AppColors.warning, () => openStatus('IN_PROGRESS')),
                        _StatTile('Fix needed', stats.fixNeeded, Icons.build_outlined, AppColors.danger, () => openStatus('CORRECTION_REQUIRED')),
                        _StatTile('Sent', stats.sent, Icons.outbox_outlined, AppColors.charcoal, () => openStatus('SUBMITTED')),
                        _StatTile('Approved', stats.approved, Icons.verified_outlined, AppColors.success, () => openStatus('APPROVED')),
                        _StatTile('All cases', stats.total, Icons.folder_open, AppColors.graphite, () => openStatus(null)),
                      ],
                    ),
                    const SizedBox(height: 18),
                    GlassCard(
                      tint: AppColors.graphite,
                      borderColor: AppColors.graphite,
                      child: Row(children: [
                        _MonthStat('${stats.assignedThisMonth}', 'Assigned\nthis month'),
                        _MonthStat('${stats.sentThisMonth}', 'Completed\nthis month'),
                        _MonthStat('${stats.approvedThisMonth}', 'Approved\nthis month'),
                      ]),
                    ),
                    const SizedBox(height: 18),
                    SectionLabel('Due soon', trailing: Text('next 3 days', style: AppText.labelMd)),
                    if (due.isEmpty)
                      const GlassCard(child: Row(children: [Icon(Icons.event_available, color: AppColors.success), SizedBox(width: 10), Expanded(child: Text('Nothing due in the next 3 days.', style: AppText.bodyMd))]))
                    else
                      GlassCard(
                        padding: EdgeInsets.zero,
                        child: Column(children: [
                          for (final c in due.take(5)) ...[
                            _DueRow(c),
                            if (c != due.take(5).last) const Divider(height: 1),
                          ],
                        ]),
                      ),
                    const SizedBox(height: 18),
                    const SectionLabel('Uploads'),
                    GlassCard(
                      onTap: () => context.push('/sync'),
                      child: Row(children: [
                        IconCircle(
                          failed + conflicts > 0 ? Icons.error_outline : waiting > 0 ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined,
                          bg: failed + conflicts > 0 ? AppColors.errorContainer : waiting > 0 ? AppColors.warningContainer : const Color(0xFFEAF4EC),
                          fg: failed + conflicts > 0 ? AppColors.danger : waiting > 0 ? AppColors.warning : AppColors.success,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(failed + conflicts + waiting == 0 ? 'Everything is sent' : '$waiting waiting to send', style: AppText.titleMd),
                            Text(
                              [if (failed > 0) '$failed not sent', if (conflicts > 0) '$conflicts office changes', if (failed + conflicts == 0) 'Tap to see uploads'].join(' · '),
                              style: AppText.labelMd,
                            ),
                          ]),
                        ),
                        const Icon(Icons.chevron_right),
                      ]),
                    ),
                    const SizedBox(height: 18),
                    const SectionLabel('By case type'),
                    _BarsCard([for (final t in stats.byType()) (t.name, t.total, Color(t.color))]),
                    const SizedBox(height: 18),
                    const SectionLabel('By bank'),
                    _BarsCard([for (final e in stats.byBank()) (e.key, e.value, AppColors.graphite)]),
                    const SizedBox(height: 8),
                    const Text('Counts are from the cases saved on this phone.', textAlign: TextAlign.center, style: AppText.labelMd),
                  ]),
          ),
        ),
      ]),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction(this.icon, this.label, this.onTap, {super.key, this.badge = 0});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Column(children: [
            Badge(
              isLabelVisible: badge > 0,
              label: Text('$badge'),
              backgroundColor: AppColors.vermilion,
              child: Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(color: on ? AppColors.vermilion : AppColors.sand, borderRadius: BorderRadius.circular(18)),
                child: Icon(icon, color: on ? Colors.white : AppColors.charcoal, size: 28),
              ),
            ),
            const SizedBox(height: 6),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.labelMd.copyWith(fontWeight: FontWeight.w700, color: on ? AppColors.graphite : AppColors.charcoal)),
          ]),
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile(this.label, this.value, this.icon, this.color, this.onTap);
  final String label;
  final int value;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: const EdgeInsets.all(10),
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Icon(icon, color: color, size: 22),
          FittedBox(fit: BoxFit.scaleDown, child: Text('$value', style: TextStyle(fontFamily: AppFonts.display, fontSize: 26, fontWeight: FontWeight.w800, color: color, height: 1))),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.labelMd),
        ]),
      );
}

class _MonthStat extends StatelessWidget {
  const _MonthStat(this.value, this.label);
  final String value, label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(children: [
          Text(value, style: const TextStyle(fontFamily: AppFonts.display, fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
          Text(label, textAlign: TextAlign.center, style: AppText.onDarkBody.copyWith(fontSize: 12.5)),
        ]),
      );
}

class _DueRow extends StatelessWidget {
  const _DueRow(this.c);
  final WorkingCase c;

  @override
  Widget build(BuildContext context) {
    final d = parseDate(c.snapshot['dueDate'])!;
    final today = DateUtils.dateOnly(DateTime.now());
    final late = d.isBefore(today);
    final isToday = DateUtils.isSameDay(d, today);
    return ListTile(
      onTap: () => context.push('/case/${c.id}'),
      title: Text(c.applicantName ?? c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.titleMd),
      subtitle: Text('${c.financeCompanyName} · ${c.referenceNo}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.labelMd),
      trailing: Pill(
        late ? 'Late' : isToday ? 'Today' : fmtDate(d.toIso8601String()),
        bg: late || isToday ? AppColors.errorContainer : AppColors.sand,
        fg: late || isToday ? AppColors.danger : AppColors.graphite,
      ),
    );
  }
}

class _BarsCard extends StatelessWidget {
  const _BarsCard(this.rows);
  final List<(String, int, Color)> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const GlassCard(child: Text('No cases on this phone yet.', style: AppText.labelMd));
    final max = rows.map((r) => r.$2).reduce((a, b) => a > b ? a : b);
    return GlassCard(
      child: Column(children: [
        for (final r in rows) ...[
          Row(children: [
            Expanded(child: Text(r.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.bodyMd)),
            Text('${r.$2}', style: AppText.labelLg),
          ]),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: max == 0 ? 0 : r.$2 / max, minHeight: 8, color: r.$3, backgroundColor: AppColors.sand),
          ),
          if (r != rows.last) const SizedBox(height: 12),
        ],
      ]),
    );
  }
}
