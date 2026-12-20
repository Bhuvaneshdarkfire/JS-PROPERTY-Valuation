import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/working_case.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/glass.dart';
import 'case_progress.dart';

/// Top of the "My Cases" home: greeting, progress ring and upload status,
/// plus the fix-needed alert and the "continue" strip. All computed from the
/// cases saved on the phone, so it works offline.

String greeting(DateTime now) => now.hour < 12 ? 'Good morning' : now.hour < 17 ? 'Good afternoon' : 'Good evening';

Future<void> syncNow(BuildContext context, WidgetRef ref) async {
  final r = await ref.read(syncControllerProvider.notifier).sync();
  if (context.mounted) showSnack(context, r.summary(), error: !r.ok);
}

/// The case to continue: the editable case edited most recently on this phone,
/// else the latest in-progress case.
WorkingCase? continueCase(List<WorkingCase> list) {
  final editable = list.where((c) => c.editable).toList();
  final touched = editable.where((c) => lastLocalSave(c) != null).toList()..sort((a, b) => lastLocalSave(b)!.compareTo(lastLocalSave(a)!));
  if (touched.isNotEmpty) return touched.first;
  final inProgress = editable.where((c) => c.status == 'IN_PROGRESS').toList()
    ..sort((a, b) => (b.snapshot['assignedAt'] ?? '').toString().compareTo((a.snapshot['assignedAt'] ?? '').toString()));
  return inProgress.firstOrNull;
}

class CasesHero extends ConsumerWidget {
  const CasesHero({super.key, this.compact = false});

  /// Slim "My Cases" bar for the Cases tab (title, case count, upload state).
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).value;
    final sync = ref.watch(syncControllerProvider);
    final online = ref.watch(isOnlineProvider).value ?? true;
    final counts = ref.watch(syncCountsProvider).value ?? const {};
    final pending = counts.entries.where((e) => e.key != 'upload_done').fold(0, (t, e) => t + e.value);
    final list = ref.watch(caseListProvider).value ?? const <WorkingCase>[];
    // Real progress: cases already sent to the office out of all cases on this phone.
    final sent = list.where((c) => const ['SUBMITTED', 'UNDER_REVIEW', 'RESUBMITTED', 'APPROVED'].contains(c.status)).length;
    final name = user?.fullName ?? '';
    final now = DateTime.now();

    final (pillText, pillIcon, dot) = sync.running
        ? ('Sending…', Icons.sync, AppColors.vermilion)
        : !online
            ? (pending > 0 ? 'No internet · Saved on phone ($pending waiting to send)' : 'No internet · Saved on phone', Icons.cloud_off, AppColors.warning)
            : pending > 0
                ? ('$pending waiting to send · Tap to send', Icons.cloud_upload_outlined, AppColors.warning)
                : ('All sent ✓', Icons.cloud_done_outlined, const Color(0xFF5BBF77));

    if (compact) {
      return Container(
        color: AppColors.graphite,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 12),
            child: Row(children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: AppColors.vermilion, borderRadius: BorderRadius.circular(8)),
                padding: const EdgeInsets.all(4),
                child: Image.asset('assets/brand/mark_white.png', fit: BoxFit.contain, semanticLabel: 'JS'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('My Cases', style: TextStyle(fontFamily: AppFonts.display, fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white)),
                  Text('${list.length} case${list.length == 1 ? '' : 's'} · $sent sent', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.sand)),
                ]),
              ),
              Semantics(
                button: true,
                label: pillText,
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => context.push('/sync'),
                  child: Container(
                    key: const ValueKey('cases-online-pill'),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: !online || pending > 0 ? AppColors.warning : AppColors.success, borderRadius: BorderRadius.circular(999)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(!online ? Icons.schedule : pending > 0 ? Icons.cloud_upload_outlined : Icons.check_circle, size: 14, color: Colors.white),
                      const SizedBox(width: 4),
                      Text(!online ? (pending > 0 ? 'Offline · $pending Waiting' : 'Offline') : pending > 0 ? '$pending Waiting' : 'Online ✓', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
                    ]),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Material(
                color: AppColors.graphiteSoft,
                shape: const CircleBorder(),
                child: IconButton(
                  tooltip: 'Send & check for new cases',
                  onPressed: sync.running ? null : () => syncNow(context, ref),
                  icon: Icon(Icons.sync, color: sync.running ? AppColors.charcoal : Colors.white, size: 20),
                ),
              ),
            ]),
          ),
        ),
      );
    }

    return Container(
      color: AppColors.graphite,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(DateFormat('EEEE, d MMM').format(now), style: AppText.onDarkBody),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(name.trim().isEmpty ? '${greeting(now)}!' : '${greeting(now)}, ${name.trim().split(' ').first}!', maxLines: 1, style: const TextStyle(fontFamily: AppFonts.display, fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
                  ),
                ]),
              ),
              if (list.isNotEmpty) _ProgressRing(done: sent, total: list.length),
              const SizedBox(width: 6),
            ]),
            const SizedBox(height: 14),
            Tooltip(
              message: sync.lastSyncAt == null ? 'Not sent yet — tap to send' : 'Last sent ${fmtDateTime(sync.lastSyncAt!.toIso8601String())} — tap to send',
              child: Material(
                color: AppColors.graphiteSoft,
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: sync.running ? null : () => syncNow(context, ref),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(width: 9, height: 9, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
                      const SizedBox(width: 8),
                      Flexible(child: Text(pillText, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600))),
                      const SizedBox(width: 8),
                      Icon(sync.running ? Icons.sync : Icons.refresh_rounded, size: 18, color: const Color(0xFFC9CBCE)),
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Circular progress: cases sent to the office out of all cases on the phone.
class _ProgressRing extends StatelessWidget {
  const _ProgressRing({required this.done, required this.total});
  final int done, total;
  @override
  Widget build(BuildContext context) => Semantics(
        label: '$done of $total cases sent',
        excludeSemantics: true,
        child: SizedBox(
          width: 64,
          height: 64,
          child: Stack(alignment: Alignment.center, children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: total == 0 ? 0 : done / total,
                strokeWidth: 6,
                strokeCap: StrokeCap.round,
                backgroundColor: AppColors.graphiteSoft,
                color: AppColors.vermilion,
              ),
            ),
            Column(mainAxisSize: MainAxisSize.min, children: [
              Text('$done/$total', style: const TextStyle(fontFamily: AppFonts.display, fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white)),
              const Text('sent', style: TextStyle(fontSize: 11, color: Color(0xFFC9CBCE))),
            ]),
          ]),
        ),
      );
}

class CorrectionAlert extends StatelessWidget {
  const CorrectionAlert(this.cases, {super.key, required this.onShowAll});
  final List<WorkingCase> cases;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final first = cases.first;
    final comment = (first.snapshot['reviewComments'] as List? ?? const []).where((r) => r is Map && r['resolvedAt'] == null).map((r) => r['comment'].toString()).firstOrNull;
    return GlassCard(
      tint: AppColors.errorContainer,
      borderColor: AppColors.danger.withValues(alpha: 0.4),
      padding: const EdgeInsets.all(14),
      onTap: () => cases.length == 1 ? context.push('/case/${first.id}') : onShowAll(),
      child: Row(children: [
        const IconCircle(Icons.build_circle_outlined, size: 44, bg: AppColors.danger, fg: Colors.white),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${cases.length} case${cases.length == 1 ? ' needs' : 's need'} correction', style: AppText.titleMd.copyWith(color: AppColors.onErrorContainer)),
            Text(comment == null ? 'Open ${first.referenceNo} to see what to fix' : '${first.referenceNo}: $comment',
                maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.bodyMd.copyWith(color: AppColors.onErrorContainer)),
          ]),
        ),
        const Icon(Icons.chevron_right, color: AppColors.onErrorContainer),
      ]),
    );
  }
}

class ContinueStrip extends StatelessWidget {
  const ContinueStrip(this.c, {super.key});
  final WorkingCase c;

  @override
  Widget build(BuildContext context) {
    final sections = caseSections(c);
    final done = completedSections(sections);
    final saved = lastLocalSave(c);
    return GlassCard(
      key: const ValueKey('continue-strip'),
      borderColor: AppColors.vermilion.withValues(alpha: 0.35),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      onTap: () => context.push('/case/${c.id}'),
      child: Row(children: [
        SizedBox(
          width: 46,
          height: 46,
          child: Stack(alignment: Alignment.center, children: [
            SizedBox.expand(child: CircularProgressIndicator(value: done / sections.length, strokeWidth: 5, strokeCap: StrokeCap.round)),
            Text('${(done / sections.length * 100).round()}%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.vermilion)),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Continue inspection', style: AppText.labelMd),
            Text(c.applicantName ?? c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.titleMd),
            Text('${c.referenceNo} · ${saved == null ? '$done of ${sections.length} done' : 'Saved on phone ${timeAgo(saved)}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.labelMd),
          ]),
        ),
        const Icon(Icons.play_circle_fill_rounded, color: AppColors.vermilion, size: 38),
      ]),
    );
  }
}
