import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/working_case.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/glass.dart';
import 'case_progress.dart';
import 'case_type_chip.dart';
import 'case_repository.dart';

export 'case_progress.dart' show CaseProgress;

/// Case overview: summary, progress and the 9-step inspection checklist.
class CaseDetailScreen extends ConsumerWidget {
  const CaseDetailScreen(this.caseId, {super.key});
  final String caseId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(caseProvider(caseId));
    return async.when(
      loading: () => Scaffold(appBar: AppBar(title: const Text('Case Overview')), body: const SkeletonList()),
      error: (e, _) => Scaffold(appBar: AppBar(title: const Text('Case Overview')), body: ErrorView(e)),
      data: (c) {
        if (c == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Case Overview')),
            body: const EmptyState(icon: Icons.search_off, title: 'Case not available on this device', message: 'Sync to download your assigned cases.'),
          );
        }
        final sections = caseSections(c);
        final next = nextSection(sections);
        final review = sections.last;
        final steps = sections.where((x) => x.number <= 9).toList();
        final left = steps.where((x) => x.state == SectionState.required || x.state == SectionState.next || x.state == SectionState.reviewer).length;
        return Scaffold(
          body: Column(children: [
            _Header(c: c, sections: sections, onHistory: () => _history(context, ref, c.id)),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () => ref.read(syncControllerProvider.notifier).sync(),
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [
                  ..._notices(context, c),
                  const SizedBox(height: 12),
                  _Summary(c: c, sections: sections),
                  const SizedBox(height: 20),
                  SectionLabel('Inspection checklist', trailing: Text('Tap a box to open', style: AppText.labelMd)),
                  LayoutBuilder(builder: (context, box) {
                    final cols = box.maxWidth < 330 ? 1 : 2;
                    final w = (box.maxWidth - 12 * (cols - 1)) / cols;
                    return Wrap(spacing: 12, runSpacing: 12, children: [
                      for (final s in steps) SizedBox(width: w, child: _SectionTile(s, comment: _commentFor(c, s.key))),
                    ]);
                  }),
                  const SizedBox(height: 12),
                  _SectionTile(review, wide: true),
                  const SizedBox(height: 12),
                  _SavedBar(c),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(onPressed: () => context.push('/case/${c.id}/preview'), icon: const Icon(Icons.picture_as_pdf_outlined), label: const Text('Report preview')),
                ]),
              ),
            ),
            StickyActionBar(
              child: FilledButton(
                onPressed: () => context.push(next?.route ?? review.route),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(
                    child: Text(
                      !c.editable
                          ? 'View Review Summary'
                          : next == null || next.number == 10
                              ? review.title
                              : next.state == SectionState.reviewer
                                  ? 'Fix ${next.title}'
                                  : 'Continue ${next.title}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (c.editable && left > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
                      child: Text('$left left', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.vermilion)),
                    )
                  else
                    const Icon(Icons.arrow_forward, size: 20),
                ]),
              ),
            ),
          ]),
        );
      },
    );
  }

  static String? _commentFor(WorkingCase c, String key) {
    if (c.status != 'CORRECTION_REQUIRED') return null;
    for (final r in (c.snapshot['reviewComments'] as List? ?? const [])) {
      if (r is Map && r['resolvedAt'] == null && r['section'] == key) return r['comment']?.toString();
    }
    return null;
  }

  List<Widget> _notices(BuildContext context, WorkingCase c) {
    final general = (c.snapshot['reviewComments'] as List? ?? const [])
        .where((r) => r is Map && r['resolvedAt'] == null && (r['section'] == null || r['section'] == 'decision'))
        .toList();
    final instructions = (c.snapshot['instructions'] ?? '').toString();
    return [
      _RevokedNotice(c),
      if (general.isNotEmpty) ...[
        const SizedBox(height: 4),
        AlertBanner(
          icon: Icons.chat_bubble_outline,
          title: 'Reviewer comments',
          accentBar: true,
          text: [for (var i = 0; i < general.length; i++) '${i + 1}. ${general[i]['comment']}'].join('\n'),
        ),
      ],
      if (c.conflictCount + c.failedCount > 0) ...[
        const SizedBox(height: 12),
        AlertBanner(
          icon: c.conflictCount > 0 ? Icons.notifications_active_outlined : Icons.error_outline,
          tone: c.conflictCount > 0 ? Tone.warning : Tone.danger,
          text: c.conflictCount > 0
              ? 'Office updated this case while you were offline. Your work is safe on the phone.'
              : 'Some changes were not sent. Your work is safe on the phone.',
          action: FilledButton(
            onPressed: () => context.push('/sync'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.graphite, minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 14), textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            child: Text(c.conflictCount > 0 ? 'See Update' : 'Fix'),
          ),
        ),
      ],
      if (instructions.isNotEmpty) ...[
        const SizedBox(height: 12),
        AlertBanner(icon: Icons.assignment_outlined, title: 'Instructions from admin', text: instructions),
      ],
    ];
  }

  Future<void> _history(BuildContext context, WidgetRef ref, String id) async {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (_, scroll) => FutureBuilder<List<dynamic>>(
          future: ref.read(caseRepositoryProvider).history(id),
          builder: (_, s) {
            if (s.hasError) return ErrorView('History needs a connection. ${s.error}');
            if (!s.hasData) return const Center(child: CircularProgressIndicator());
            return ListView(controller: scroll, padding: const EdgeInsets.all(16), children: [
              const Text('Status history', style: AppText.headlineMd),
              const SizedBox(height: 12),
              for (final h in s.data!)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.circle, size: 12, color: AppColors.vermilion),
                  title: Row(children: [StatusChip(h['toStatus'], dense: true)]),
                  subtitle: Text('${fmtDateTime(h['createdAt'])} · ${h['changedBy']?['fullName'] ?? ''}${h['comment'] != null ? '\n${h['comment']}' : ''}'),
                ),
            ]);
          },
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.c, required this.sections, required this.onHistory});
  final WorkingCase c;
  final List<CaseSection> sections;
  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final done = completedSections(sections);
    final online = ref.watch(isOnlineProvider).value ?? true;
    final who = c.applicantName ?? c.property['ownerName']?.toString();
    return Container(
      color: AppColors.graphite,
      child: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 12, 10),
            child: Row(children: [
              const BackButton(color: Colors.white),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(who ?? c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: AppFonts.display, fontSize: 18, height: 1.25, fontWeight: FontWeight.w800, color: Colors.white)),
                  Text('${c.referenceNo}${c.financeCompany == null ? '' : ' · ${c.financeCompanyName}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.sand)),
                ]),
              ),
              IconButton(tooltip: 'Status history', icon: const Icon(Icons.history, color: Colors.white), onPressed: onHistory),
              Container(
                key: const ValueKey('hub-done-pill'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: AppColors.graphiteSoft, borderRadius: BorderRadius.circular(999)),
                child: Text('$done of ${sections.length} Done', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: online ? 'Online' : 'Offline · work is saved on the phone',
                child: Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: online ? const Color(0xFF5BBF77) : AppColors.warning)),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Row(children: [StatusChip(c.status, dense: true)]),
          ),
          // Slim progress strip, as wide as the screen.
          Semantics(
            label: '$done of ${sections.length} sections completed',
            child: ProgressTrack(done / sections.length, height: 6, radius: 0, color: done == sections.length ? const Color(0xFF5BBF77) : AppColors.vermilion, background: AppColors.graphiteSoft),
          ),
        ]),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.c, required this.sections});
  final WorkingCase c;
  final List<CaseSection> sections;

  @override
  Widget build(BuildContext context) {
    final p = c.property;
    final lat = toDouble(p['latitude']), lng = toDouble(p['longitude']);
    final address = [p['addressLine1'], p['addressLine2'], p['locality'], p['city'], p['district'], p['state'], p['pincode']]
        .where((x) => x != null && x.toString().isNotEmpty)
        .join(', ');
    final saved = lastLocalSave(c);
    final unsynced = c.pendingCount + c.failedCount + c.conflictCount;
    final meta = [p['ownerName'] != null ? 'Owner: ${p['ownerName']}' : null, p['propertyType']].whereType<String>().join(' · ');
    Widget line(IconData icon, Widget text) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, size: 18, color: AppColors.charcoal)),
            const SizedBox(width: 6),
            Expanded(child: text),
          ]),
        );
    return GlassCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(c.title, style: AppText.headlineMd),
        if (meta.isNotEmpty) Text(meta, style: AppText.bodyMd),
        if (c.caseType != null) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            CaseTypeChip(c.caseType!),
            if (c.caseType!.tracksStages)
              Text(
                c.inspection['constructionStage'] != null
                    ? 'Stage: ${c.inspection['constructionStage']}${c.inspection['stageProgress'] != null ? ' (${c.inspection['stageProgress']}%)' : ''}'
                    : c.caseType!.requireStage ? 'Construction stage required' : 'Construction stage not recorded',
                key: const ValueKey('case-stage-summary'),
                style: AppText.labelMd.copyWith(color: c.inspection['constructionStage'] == null && c.caseType!.requireStage ? AppColors.warning : AppColors.textMuted),
              ),
          ]),
        ],
        const SizedBox(height: 6),
        line(Icons.location_on_outlined, Text(address.isEmpty ? 'Address not entered yet' : address, style: AppText.bodyMd)),
        if (lat != null && lng != null)
          line(Icons.my_location, Text('${lat.abs().toStringAsFixed(4)}° ${lat >= 0 ? 'N' : 'S'}, ${lng.abs().toStringAsFixed(4)}° ${lng >= 0 ? 'E' : 'W'}', style: AppText.mono)),
        line(Icons.calendar_today_outlined, Text(
          ['Assigned ${fmtDate(c.snapshot['assignedAt'])}', if (c.snapshot['dueDate'] != null) 'Due ${fmtDate(c.snapshot['dueDate'])}'].join(' · '),
          style: AppText.bodyMd,
        )),
        line(Icons.account_balance_outlined, Text(c.financeCompanyName, style: AppText.bodyMd.copyWith(fontStyle: c.financeCompany == null ? FontStyle.italic : null))),
        if (c.applicantName != null) line(Icons.badge_outlined, Text('Applicant: ${c.applicantName}', style: AppText.bodyMd)),
        if ((c.snapshot['financeReference'] ?? '').toString().isNotEmpty) line(Icons.tag, Text('Finance ref: ${c.snapshot['financeReference']}', style: AppText.bodyMd)),
        if ((c.snapshot['clientName'] ?? '').toString().isNotEmpty && c.financeCompany == null) line(Icons.apartment_outlined, Text('Client: ${c.snapshot['clientName']}', style: AppText.bodyMd)),
        const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider(height: 1)),
        Row(children: [
          Icon(unsynced > 0 ? Icons.phone_android : Icons.cloud_done_outlined, size: 18, color: unsynced > 0 ? AppColors.warning : AppColors.success),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              [
                if (saved != null) 'Saved on phone ${timeAgo(saved)}',
                unsynced > 0 ? '$unsynced item${unsynced == 1 ? '' : 's'} waiting to send' : 'All changes sent',
              ].join(' · '),
              style: AppText.labelMd,
            ),
          ),
        ]),
      ]),
    );
  }
}

/// "All changes saved on phone" reassurance, from the real local save time and sync queue.
class _SavedBar extends StatelessWidget {
  const _SavedBar(this.c);
  final WorkingCase c;
  @override
  Widget build(BuildContext context) {
    final saved = lastLocalSave(c);
    final waiting = c.pendingCount + c.failedCount + c.conflictCount;
    return Container(
      key: const ValueKey('hub-saved-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(color: AppColors.sand, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        Icon(waiting > 0 ? Icons.cloud_upload_outlined : Icons.offline_pin_outlined, size: 20, color: waiting > 0 ? AppColors.warning : AppColors.success),
        const SizedBox(width: 8),
        Expanded(child: Text(waiting > 0 ? 'Saved on phone · $waiting waiting to send' : 'All changes saved on phone', style: AppText.labelMd.copyWith(color: AppColors.graphite, fontWeight: FontWeight.w600))),
        if (saved != null) Text(timeAgo(saved), style: AppText.labelMd),
      ]),
    );
  }
}

/// Short, plain names for the checklist tiles (the full title stays in the screen header).
const _shortTitles = {
  'property': 'Property',
  'owner': 'Owner & Papers',
  'inspection': 'Site Visit',
  'valuation': 'Valuation',
  'measurements': 'Room Sizes',
  'drawings': 'Sketch',
  'photos': 'Site Photos',
  'documents': 'Documents',
  'location': 'Site Location',
};

class _SectionTile extends StatelessWidget {
  const _SectionTile(this.s, {this.comment, this.wide = false});
  final CaseSection s;
  final String? comment;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final (pillText, pillBg, pillFg, border) = switch (s.state) {
      SectionState.done => ('Done ✓', AppColors.successContainer, AppColors.success, null),
      SectionState.reviewer => ('Fix needed', AppColors.vermilionTint, AppColors.vermilion, AppColors.vermilion),
      SectionState.next => ('Do next', AppColors.vermilion, Colors.white, AppColors.vermilion),
      SectionState.required => ('Needed', AppColors.errorContainer, AppColors.danger, null),
      SectionState.optional => ('Optional', AppColors.sand, AppColors.charcoal, null),
      SectionState.locked => ('Later', AppColors.sand, AppColors.charcoal, null),
    };
    final title = '${s.number}. ${_shortTitles[s.key] ?? s.title}';
    final sub = Text(comment != null ? 'Reviewer: $comment' : s.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.labelMd.copyWith(color: comment != null ? AppColors.vermilion : AppColors.charcoal));
    final iconCircle = IconCircle(s.state == SectionState.done ? Icons.check_rounded : s.icon,
        size: 48, bg: s.state == SectionState.done ? AppColors.successContainer : s.state == SectionState.next ? AppColors.vermilionTint : AppColors.sand, fg: s.state == SectionState.done ? AppColors.success : s.state == SectionState.next ? AppColors.vermilion : AppColors.graphite);
    final pill = Pill(pillText, bg: pillBg, fg: pillFg);
    return Semantics(
      button: true,
      label: '${s.title}, $pillText',
      child: GlassCard(
        padding: const EdgeInsets.all(14),
        borderColor: border?.withValues(alpha: 0.8),
        onTap: () => context.push(s.route),
        child: wide
            ? Row(children: [
                iconCircle,
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${s.number}. ${s.title}', style: AppText.titleMd), const SizedBox(height: 2), sub])),
                const SizedBox(width: 8),
                pill,
              ])
            : ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 128),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [iconCircle, const SizedBox(width: 6), Expanded(child: Align(alignment: Alignment.topRight, child: pill))]),
                  const SizedBox(height: 12),
                  Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.titleMd),
                  const SizedBox(height: 2),
                  sub,
                ]),
              ),
      ),
    );
  }
}

/// Shown when the server no longer lists this case for the engineer (reassigned or
/// withdrawn while offline). Local work can no longer be sent; the engineer may discard it.
class _RevokedNotice extends ConsumerWidget {
  const _RevokedNotice(this.c);
  final WorkingCase c;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(revokedCasesProvider).value?.contains(c.id) != true) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GlassCard(
        tint: AppColors.errorContainer,
        borderColor: AppColors.danger.withValues(alpha: 0.4),
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.person_off_outlined, color: AppColors.onErrorContainer),
            SizedBox(width: 8),
            Expanded(child: Text('No longer assigned to you', style: TextStyle(fontFamily: AppFonts.body, fontWeight: FontWeight.w700, color: AppColors.onErrorContainer))),
          ]),
          const SizedBox(height: 6),
          const Text('The office gave this case to someone else while you were offline. Changes on this phone can no longer be sent. Call your office if you need them.', style: TextStyle(fontFamily: AppFonts.body, color: AppColors.onErrorContainer)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.delete_sweep_outlined),
            label: const Text('Remove copy from this phone'),
            onPressed: () async {
              if (!await confirm(context, 'Remove from this phone?', 'All changes and photos not yet sent for this case will be deleted from this phone.', ok: 'Remove', destructive: true)) return;
              await ref.read(caseRepositoryProvider).discardLocalCase(c.id);
              if (context.mounted) context.go('/cases');
            },
          ),
        ]),
      ),
    );
  }
}
