import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/working_case.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/glass.dart';
import 'case_progress.dart';
import 'case_type_chip.dart';

String caseLocation(WorkingCase c) {
  final p = c.property;
  return [p['addressLine1'], p['locality'], p['city']].where((x) => x != null && x.toString().isNotEmpty).join(', ');
}

/// "Residential · Fairlands, Salem" style line.
String caseSubtitle(WorkingCase c) {
  final p = c.property;
  final place = [p['locality'], p['city']].where((x) => x != null && x.toString().isNotEmpty).join(', ');
  return [p['propertyType'], place.isEmpty ? null : place].where((x) => x != null && x.toString().isNotEmpty).join(' · ');
}

int openCommentCount(WorkingCase c) => (c.snapshot['reviewComments'] as List? ?? const []).where((r) => r is Map && r['resolvedAt'] == null).length;

/// Colour of the card's left bar: red-orange = fix needed, amber = working,
/// green = sent / approved, graphite = to do, sand = closed.
Color caseAccent(String status) => switch (status) {
      'CORRECTION_REQUIRED' => AppColors.vermilion,
      'IN_PROGRESS' => AppColors.warning,
      'SUBMITTED' || 'RESUBMITTED' || 'UNDER_REVIEW' || 'APPROVED' => AppColors.success,
      'NEW' || 'ASSIGNED' => AppColors.graphite,
      _ => AppColors.outline,
    };

/// Card with a 5px coloured left bar.
class _AccentCard extends StatelessWidget {
  const _AccentCard({required this.accent, required this.child, this.onTap});
  final Color accent;
  final Widget child;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => GlassCard(
        padding: EdgeInsets.zero,
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(width: 5, color: accent),
            Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(16, 14, 14, 14), child: child)),
          ]),
        ),
      );
}

/// Case card for "My Cases" and the home screen.
class CaseCard extends StatelessWidget {
  const CaseCard(this.c, {super.key, this.compact = false});
  final WorkingCase c;

  /// Compact: a single tappable row (home screen "Today's cases").
  final bool compact;

  @override
  Widget build(BuildContext context) {
    void open() => context.push('/case/${c.id}');
    final subtitle = caseSubtitle(c);
    final accent = caseAccent(c.status);
    if (compact) {
      return _AccentCard(
        accent: accent,
        onTap: open,
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                StatusChip(c.status, dense: true),
                if (c.caseType != null) CaseTypeChip(c.caseType!, dense: true),
              ]),
              const SizedBox(height: 6),
              Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.titleMd),
              Text(c.referenceNo, style: AppText.mono),
              if (subtitle.isNotEmpty) Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.bodyMd),
              if (c.financeCompany != null) Text(c.financeCompanyName, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.labelMd.copyWith(color: AppColors.graphite, fontWeight: FontWeight.w600)),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppColors.charcoal, size: 28),
        ]),
      );
    }

    final sections = caseSections(c);
    final done = completedSections(sections);
    final pct = done / sections.length;
    final due = parseDate(c.snapshot['dueDate']);
    final today = DateUtils.dateOnly(DateTime.now());
    final overdue = due != null && due.isBefore(DateTime.now()) && c.editable;
    final dueToday = due != null && DateUtils.isSameDay(due, today) && c.editable;
    final correction = c.status == 'CORRECTION_REQUIRED';
    final unsynced = c.pendingCount + c.failedCount + c.conflictCount;
    final comments = openCommentCount(c);
    final firstNote = (c.snapshot['reviewComments'] as List? ?? const []).where((r) => r is Map && r['resolvedAt'] == null).map((r) => r['comment'].toString()).firstOrNull;

    final (actionLabel, primaryAction) = switch (c.status) {
      'CORRECTION_REQUIRED' => ('Fix now', true),
      'IN_PROGRESS' => ('Continue', true),
      'ASSIGNED' || 'NEW' => ('Open Case', false),
      _ => ('View Case', false),
    };
    final barColor = pct >= 1 ? AppColors.success : accent == AppColors.graphite ? AppColors.vermilion : accent;

    final owner = c.property['ownerName']?.toString();
    final headline = c.applicantName ?? owner ?? c.title;
    final (syncText, syncIcon, syncColor) = c.conflictCount > 0
        ? ('Office changed this', Icons.call_split, AppColors.danger)
        : c.failedCount > 0
            ? ('${c.failedCount} not sent', Icons.error_outline, AppColors.danger)
            : unsynced > 0
                ? ('Waiting to send · $unsynced', Icons.cloud_upload_outlined, AppColors.warning)
                : ('Saved on phone', Icons.offline_pin_outlined, AppColors.success);

    return _AccentCard(
      accent: accent,
      onTap: open,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Ticket + case type on the left, status on the right.
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(c.referenceNo, style: AppText.mono.copyWith(fontSize: 12, fontWeight: FontWeight.w700)),
              if (c.caseType != null) CaseTypeChip(c.caseType!, dense: true),
            ]),
          ),
          const SizedBox(width: 8),
          StatusChip(c.status, dense: true),
        ]),
        const SizedBox(height: 10),
        Text(headline, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.headlineMd),
        const SizedBox(height: 2),
        Wrap(children: [
          Text(c.financeCompanyName, style: AppText.bodyMd.copyWith(fontStyle: c.financeCompany == null ? FontStyle.italic : null)),
          if (owner != null) ...[Text(' · ', style: AppText.bodyMd), Text('Owner: $owner', style: AppText.bodyMd)],
        ]),
        const SizedBox(height: 6),
        _InfoLine(Icons.home_work_outlined, [c.title, if (subtitle.isNotEmpty) subtitle].join(' · ')),
        const SizedBox(height: 12),
        if (c.editable) ...[
          Row(children: [
            Expanded(child: Text('${(pct * 100).round()}% Done ($done/${sections.length})', style: AppText.labelMd.copyWith(color: pct >= 1 ? AppColors.success : AppColors.charcoal, fontWeight: FontWeight.w700))),
            Icon(syncIcon, size: 15, color: syncColor),
            const SizedBox(width: 4),
            Text(syncText, style: AppText.labelMd.copyWith(color: syncColor, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 6),
          ProgressTrack(pct, height: 8, color: barColor),
        ] else
          Text(
            [
              'Assigned ${fmtDate(c.snapshot['assignedAt'])}',
              c.snapshot['submittedAt'] != null ? 'Sent ${fmtDate(c.snapshot['submittedAt'])}' : null,
              'Read-only',
            ].whereType<String>().join(' · '),
            style: AppText.bodyMd,
          ),
        if (correction && (firstNote != null || comments > 0)) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(color: AppColors.sand, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              const Icon(Icons.sticky_note_2, size: 18, color: AppColors.warning),
              const SizedBox(width: 8),
              Expanded(child: Text(firstNote == null ? '$comments office note${comments == 1 ? '' : 's'}' : 'Office note: $firstNote${comments > 1 ? '  (+${comments - 1} more)' : ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.bodyMd.copyWith(color: AppColors.graphite))),
            ]),
          ),
        ],
        if (c.editable) ...[
          const SizedBox(height: 10),
          Row(children: [
            Icon(due == null ? Icons.event_outlined : Icons.schedule, size: 16, color: overdue || dueToday ? AppColors.danger : AppColors.charcoal),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                due == null
                    ? 'Assigned ${fmtDate(c.snapshot['assignedAt'])}'
                    : '${overdue && !dueToday ? 'Late · ${fmtDate(due.toIso8601String())}' : dueToday ? 'Due Today' : 'Due ${fmtDate(due.toIso8601String())}'} · Assigned ${fmtDate(c.snapshot['assignedAt'])}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.labelMd.copyWith(color: overdue || dueToday ? AppColors.danger : AppColors.charcoal, fontWeight: FontWeight.w700),
              ),
            ),
          ]),
        ],
        const SizedBox(height: 10),
        const Divider(height: 1),
        const SizedBox(height: 8),
        Builder(builder: (context) {
          final narrow = MediaQuery.sizeOf(context).width < 370; // small phones: icon-only shortcuts
          return Row(children: [
            _QuickChip(Icons.location_on_outlined, narrow ? null : 'Map', 'Site location', () => context.push('/case/${c.id}/location'), key: ValueKey('card-location-${c.id}')),
            const SizedBox(width: 6),
            _QuickChip(Icons.photo_camera_outlined, narrow ? null : 'Photos', 'Photos', () => context.push('/case/${c.id}/photos'), key: ValueKey('card-photos-${c.id}')),
            const Spacer(),
            Flexible(
              flex: 4,
              child: Text(actionLabel, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: AppText.labelLg.copyWith(color: primaryAction ? AppColors.vermilion : AppColors.graphite, fontWeight: FontWeight.w800)),
            ),
            Icon(Icons.chevron_right_rounded, color: primaryAction ? AppColors.vermilion : AppColors.graphite),
          ]);
        }),
      ]),
    );
  }
}

/// Small shortcut button on a case card (opens one section directly).
class _QuickChip extends StatelessWidget {
  const _QuickChip(this.icon, this.label, this.tooltip, this.onTap, {super.key});
  final IconData icon;
  final String? label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
      message: tooltip,
      child: Material(
        color: AppColors.sandLight,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 18, color: AppColors.graphite),
                if (label != null) ...[
                  const SizedBox(width: 4),
                  Text(label!, style: AppText.labelMd.copyWith(color: AppColors.graphite, fontWeight: FontWeight.w700)),
                ],
              ]),
            ),
          ),
        ),
      ));
}

class _InfoLine extends StatelessWidget {
  const _InfoLine(this.icon, this.text);
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(children: [
          Icon(icon, size: 17, color: AppColors.charcoal),
          const SizedBox(width: 6),
          Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.bodyMd.copyWith(color: AppColors.graphite))),
        ]),
      );
}
