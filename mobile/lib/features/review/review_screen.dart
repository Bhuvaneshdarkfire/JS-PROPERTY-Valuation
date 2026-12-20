import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/working_case.dart';
import '../../core/location/geo.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/glass.dart';
import '../cases/case_progress.dart';
import '../cases/case_repository.dart';
import '../location/location_widgets.dart';

/// Pre-submission review: local checklist plus the server's own completeness check.
class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen(this.caseId, {super.key});
  final String caseId;
  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  List<String>? _serverProblems;
  String? _serverError;
  bool _checking = false;

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _serverError = null;
    });
    try {
      final p = await ref.read(caseRepositoryProvider).submissionProblems(widget.caseId);
      setState(() => _serverProblems = p);
    } catch (e) {
      setState(() => _serverError = e.toString());
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(caseProvider(widget.caseId));
    final c = async.value;
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Final Check'),
          if (c != null) Text([c.referenceNo, c.applicantName].whereType<String>().join(' · '), style: AppText.onDarkBody.copyWith(fontSize: 13)),
        ]),
      ),
      bottomNavigationBar: c == null || !c.editable
          ? null
          : Builder(builder: (context) {
              final p = CaseProgress(c);
              final localReady = p.property && p.owner && p.inspection && p.measurements > 0 && p.photos > 0;
              return StickyActionBar(
                note: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(c.hasUnsynced ? Icons.phone_android : Icons.wifi_off, size: 18, color: c.hasUnsynced ? AppColors.charcoal : AppColors.warning),
                  const SizedBox(width: 6),
                  Flexible(child: Text(c.hasUnsynced ? 'Changes saved on phone will be sent when you submit.' : 'No internet? Sends automatically later', style: AppText.labelMd)),
                ]),
                child: FilledButton.icon(
                  onPressed: localReady && c.conflictCount == 0 ? () => context.push('/case/${c.id}/submit') : null,
                  icon: const Icon(Icons.send),
                  label: Text(c.status == 'CORRECTION_REQUIRED' ? 'Continue to resubmit' : 'Continue to submit'),
                ),
              );
            }),
      body: async.when(
        loading: () => const SkeletonList(),
        error: (e, _) => ErrorView(e),
        data: (c) {
          if (c == null) return const EmptyState(icon: Icons.search_off, title: 'Case not found');
          final p = CaseProgress(c);
          final items = [
            ('Property type & address', p.property, '/case/${c.id}/property', Icons.home_work_outlined),
            ('Owner details', p.owner, '/case/${c.id}/owner', Icons.badge_outlined),
            ('Inspection date & building condition', p.inspection, '/case/${c.id}/inspection', Icons.fact_check_outlined),
            ('At least one measurement', p.measurements > 0, '/case/${c.id}/measurements', Icons.straighten),
            ('At least one property photograph', p.photos > 0, '/case/${c.id}/photos', Icons.photo_camera_outlined),
            ('Property drawing (recommended)', p.drawings > 0, '/case/${c.id}/drawings', Icons.architecture),
            ('Valuation details (recommended)', p.valuation, '/case/${c.id}/valuation', Icons.currency_rupee),
          ];
          final missing = [for (final i in items.take(5)) if (!i.$2) i];
          final optionalMissing = [for (final i in items.skip(5)) if (!i.$2) i];
          final done = [for (final i in items) if (i.$2) i];
          final notes = (c.snapshot['reviewComments'] as List? ?? const []).where((r) => r is Map && r['resolvedAt'] == null).toList();
          Widget row((String, bool, String, IconData) i, {required bool needed}) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  IconCircle(i.$4, size: 42, bg: Colors.white, fg: needed ? AppColors.danger : AppColors.charcoal),
                  const SizedBox(width: 10),
                  Expanded(child: Text(i.$1, style: AppText.labelLg)),
                  if (c.editable)
                    FilledButton(
                      onPressed: () => context.push(i.$3),
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 14), backgroundColor: needed ? AppColors.vermilion : AppColors.graphite),
                      child: const Text('Add Now'),
                    ),
                ]),
              );
          return ListView(padding: const EdgeInsets.all(16), children: [
            _LocationCard(c),
            const SizedBox(height: 12),
            if (notes.isNotEmpty) ...[
              AlertBanner(
                icon: Icons.support_agent,
                title: 'Note from office',
                accentBar: true,
                text: [for (var i = 0; i < notes.length; i++) '${i + 1}. ${notes[i]['comment']}'].join('\n'),
              ),
              const SizedBox(height: 12),
            ],
            if (missing.isNotEmpty || p.missingPhotoCategories.isNotEmpty)
              GlassCard(
                tint: AppColors.errorContainer,
                borderColor: AppColors.danger.withValues(alpha: 0.35),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Almost ready! ${missing.length + (p.missingPhotoCategories.isNotEmpty && p.photos > 0 ? 1 : 0)} still needed', style: AppText.titleLg.copyWith(color: AppColors.onErrorContainer)),
                  const SizedBox(height: 6),
                  for (final i in missing) row(i, needed: true),
                  if (p.missingPhotoCategories.isNotEmpty && p.photos > 0)
                    row(('Photos still needed: ${p.missingPhotoCategories.join(', ')}', false, '/case/${c.id}/photos', Icons.add_a_photo_outlined), needed: true),
                ]),
              )
            else
              const AlertBanner(icon: Icons.check_circle, tone: Tone.success, title: 'Everything needed is done ✓', text: 'You can send this case to the office.'),
            const SizedBox(height: 12),
            if (optionalMissing.isNotEmpty) ...[
              GlassCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Good to add', style: AppText.titleMd),
                  for (final i in optionalMissing) row(i, needed: false),
                ]),
              ),
              const SizedBox(height: 12),
            ],
            GlassCard(
              tint: AppColors.successContainer,
              borderColor: AppColors.success.withValues(alpha: 0.3),
              padding: EdgeInsets.zero,
              child: Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  leading: const Icon(Icons.check_circle, color: AppColors.success),
                  title: Text('${done.length} section${done.length == 1 ? '' : 's'} completed ✓', style: AppText.titleMd.copyWith(color: AppColors.onSuccessContainer)),
                  subtitle: const Text('Tap to view', style: AppText.labelMd),
                  children: [for (final i in done) ListTile(dense: true, leading: Icon(i.$4, color: AppColors.success), title: Text(i.$1))],
                ),
              ),
            ),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Office system check',
              trailing: IconButton(tooltip: 'Check again', onPressed: _checking ? null : _check, icon: const Icon(Icons.refresh)),
              child: _checking
                  ? const LinearProgressIndicator()
                  : _serverError != null
                      ? Text('Not available offline. ($_serverError)', style: const TextStyle(color: AppColors.textMuted))
                      : _serverProblems == null
                          ? const SizedBox.shrink()
                          : _serverProblems!.isEmpty
                              ? Text(c.hasUnsynced ? 'Office copy is complete. Your latest changes will be sent first.' : 'Ready for submission.', style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.w600))
                              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  const Text('Based on data already synced:', style: TextStyle(color: AppColors.textMuted)),
                                  for (final s in _serverProblems!) Text('• $s', style: const TextStyle(color: AppColors.danger)),
                                ]),
            ),
            if (c.conflictCount > 0) ...[
              const SizedBox(height: 12),
              AlertBanner(
                icon: Icons.call_split,
                tone: Tone.warning,
                text: 'Office changed this case. Resolve conflicts first on the Uploads screen.',
                action: TextButton(onPressed: () => context.push('/sync'), child: const Text('Open')),
              ),
            ],
            const SizedBox(height: 16),
            OutlinedButton.icon(onPressed: () => context.push('/case/${c.id}/preview'), icon: const Icon(Icons.visibility_outlined), label: const Text('Preview report')),
          ]);
        },
      ),
    );
  }
}

/// Site location summary: map of the stored points, distance of the engineer's confirmed
/// point from the assigned pin, and a shortcut to adjust it (corrections are audited there).
class _LocationCard extends ConsumerWidget {
  const _LocationCard(this.c);
  final WorkingCase c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tiles = ref.watch(mapTilesProvider);
    final confirmed = [for (final l in c.locations) if (l['type'] == 'ENGINEER_CONFIRMED' || l['type'] == 'MANUAL_CORRECTION') l];
    final last = confirmed.isEmpty ? null : confirmed.last;
    final lat = last == null ? null : double.tryParse('${last['latitude']}');
    final lng = last == null ? null : double.tryParse('${last['longitude']}');
    final v = lat == null || lng == null
        ? null
        : LocationVerificationService(ref.watch(locationRulesProvider)).verify(lat: lat, lng: lng, accuracyM: double.tryParse('${last!['accuracyM']}'), assignedLat: c.assignedLat, assignedLng: c.assignedLng);
    final points = <MapPoint>[
      if (c.assignedLat != null) MapPoint(MapPointKind.assigned, c.assignedLat!, c.assignedLng!, label: 'House pin'),
      if (lat != null && lng != null) MapPoint(last!['type'] == 'MANUAL_CORRECTION' ? MapPointKind.corrected : MapPointKind.confirmed, lat, lng, label: 'You'),
    ];
    final p = c.property;
    final address = [p['addressLine1'], p['locality'], p['city']].where((x) => x != null && '$x'.isNotEmpty).join(', ');
    return GlassCard(
      key: const ValueKey('final-location-card'),
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (points.isNotEmpty)
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            child: Stack(children: [
              PropertyMap(points: points, tiles: tiles, interactive: false, height: 190),
              if (v != null) Positioned(top: 10, left: 10, child: VerificationBadge(v.result, distanceM: v.distanceM)),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(address.isEmpty ? 'Site location' : address, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.titleMd),
                Text(
                  last == null ? 'Location not confirmed yet' : last['type'] == 'MANUAL_CORRECTION' ? 'Pin adjusted by you' : 'Confirmed at the site',
                  style: AppText.labelMd.copyWith(color: last == null ? AppColors.danger : null),
                ),
              ]),
            ),
            if (c.editable)
              FilledButton.icon(
                onPressed: () => context.push('/case/${c.id}/location'),
                style: FilledButton.styleFrom(backgroundColor: AppColors.sand, foregroundColor: AppColors.graphite, minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 12)),
                icon: Icon(last == null ? Icons.my_location : Icons.edit_location_alt_outlined, size: 18),
                label: Text(last == null ? 'Check Location' : 'Adjust Pin'),
              ),
          ]),
        ),
      ]),
    );
  }
}
