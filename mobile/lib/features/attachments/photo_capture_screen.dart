import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/db/local_store.dart' show PhotoTag;
import '../../core/theme.dart';
import '../../core/location/geo.dart';
import '../../core/location/location_fix.dart';
import '../../core/providers.dart';
import '../location/capture_logic.dart';
import '../location/location_widgets.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/glass.dart';
import '../cases/case_repository.dart';
import 'attachment_actions.dart';

IconData categoryIcon(String? id) => switch (id) {
  'FRONT_EXTERIOR' => Icons.home_outlined,
  'REAR_EXTERIOR' => Icons.home_work_outlined,
  'SIDE_EXTERIOR' => Icons.view_sidebar_outlined,
  'ROAD_ACCESS' => Icons.add_road,
  'INTERIORS' => Icons.chair_outlined,
  'STRUCTURE' => Icons.foundation,
  'BOUNDARY' => Icons.fence,
  'SURROUNDINGS' => Icons.location_city,
  'UTILITIES' => Icons.water_drop_outlined,
  'LAND_PLOT' => Icons.landscape_outlined,
  'DAMAGES' => Icons.report_outlined,
  'OTHER_EVIDENCE' => Icons.photo_library_outlined,
  _ => Icons.help_outline,
};

/// A photo just taken, waiting for Save / Retake.
class _Shot {
  _Shot(this.file, this.takenAt);
  final XFile file;
  final DateTime takenAt; // the moment the camera returned the picture
  LocationFix? fix;
  double? get lat => fix?.latitude;
  double? get lng => fix?.longitude;
  double? get accuracy => fix?.accuracyM;
  bool locating = true;
  String? locationError;
}

/// Category-based capture: pick category / subcategory / floor / room once, then
/// keep shooting with "Save & Capture Next". Works offline: photos are queued.
class PhotoCaptureScreen extends ConsumerStatefulWidget {
  const PhotoCaptureScreen({super.key, required this.caseId, this.categoryId, this.picker});
  final String caseId;
  final String? categoryId;
  final ImagePicker? picker;
  @override
  ConsumerState<PhotoCaptureScreen> createState() => _PhotoCaptureScreenState();
}

class _PhotoCaptureScreenState extends ConsumerState<PhotoCaptureScreen> {
  late String _category = widget.categoryId ?? Catalog.current.byReportOrder.first.id;
  String? _sub;
  String? _floor;
  final _room = TextEditingController();
  final _caption = TextEditingController();
  _Shot? _shot;
  int _saved = 0;
  bool _busy = false;

  /// Visible progress while gallery photos are read and saved.
  String? _progress;

  ImagePicker get _picker => widget.picker ?? ImagePicker();
  PhotoCat get _cat => Catalog.current.category(_category)!;
  PhotoTag get _tag => PhotoTag(category: _category, subcategory: _sub, floor: _floor, room: _room.text.trim().isEmpty ? null : _room.text.trim());

  @override
  void dispose() {
    _room.dispose();
    _caption.dispose();
    super.dispose();
  }

  Future<void> _capture() async {
    XFile? x;
    try {
      x = await _picker.pickImage(source: ImageSource.camera, requestFullMetadata: false);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not open the camera: $e', error: true);
      return;
    }
    if (x == null || !mounted) return;
    final shot = _Shot(x, DateTime.now());
    setState(() => _shot = shot);
    // GPS for the place the photo was taken; never invented when unavailable.
    try {
      shot.fix = await ref.read(locationServiceProvider).freshFix(timeout: const Duration(seconds: 8), maxAge: ref.read(locationRulesProvider).maxFixAge);
    } catch (e) {
      shot.locationError = e.toString().replaceFirst('Exception: ', '');
    }
    shot.locating = false;
    if (mounted) setState(() {});
  }

  Future<void> _save({required bool next}) async {
    final shot = _shot;
    if (shot == null || _busy) return;
    setState(() => _busy = true);
    try {
      final img = await prepareImage(shot.file);
      await ref
          .read(caseRepositoryProvider)
          .queueUpload(
            caseId: widget.caseId,
            filePath: img.path,
            fileName: '${_category.toLowerCase()}_${shot.takenAt.millisecondsSinceEpoch}.jpg',
            mime: 'image/jpeg',
            category: _cat.legacy,
            caption: _caption.text.trim().isEmpty ? null : _caption.text.trim(),
            capturedAt: shot.takenAt,
            fix: shot.fix,
            tag: _tag,
            captureSource: 'CAMERA',
            originalSize: img.originalSize,
            compression: img.compression,
          );
      setState(() {
        _saved++;
        _shot = null;
        _caption.clear();
      });
      if (next) {
        await _capture();
      } else if (mounted) {
        await _finish();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Imported photos (e.g. from an external GPS camera app) carry only what their own EXIF
  /// says. Without EXIF GPS they get no location — the phone's current position is never used.
  Future<void> _fromGallery() async {
    final List<XFile> picked;
    try {
      picked = await _picker.pickMultiImage(requestFullMetadata: true, limit: 30);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not open the gallery: $e', error: true);
      return;
    }
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _busy = true;
      _progress = 'Reading photo details…';
    });
    final meta = ref.read(photoMetadataProvider);
    final candidates = <ImportCandidate>[];
    for (var i = 0; i < picked.length; i++) {
      if (mounted) setState(() => _progress = 'Reading photo ${i + 1} of ${picked.length}…');
      candidates.add(await readCandidate(picked[i], meta));
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _progress = null;
    });
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ImportReviewSheet(caseId: widget.caseId, candidates: candidates, categoryLabel: _cat.label),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      for (final (i, cand) in candidates.indexed) {
        if (mounted) setState(() => _progress = 'Saving photo ${i + 1} of ${candidates.length}…');
        final x = cand.file;
        final img = await prepareImage(x);
        await ref
            .read(caseRepositoryProvider)
            .queueUpload(
              caseId: widget.caseId,
              filePath: img.path,
              fileName: '${_category.toLowerCase()}_${DateTime.now().microsecondsSinceEpoch}.jpg',
              mime: 'image/jpeg',
              category: _cat.legacy,
              caption: _caption.text.trim().isEmpty ? null : _caption.text.trim(),
              tag: _tag,
              captureSource: 'GALLERY',
              capturedAt: cand.meta.capturedAt,
              fix: cand.fix,
              originalSize: img.originalSize,
              compression: img.compression,
            );
        _saved++;
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
    if (mounted) showSnack(context, '${picked.length} photo${picked.length == 1 ? '' : 's'} added to ${_cat.label}');
  }

  Future<void> _finish() async {
    final saved = _saved;
    Navigator.of(context).pop(saved);
    if (saved > 0) await uploadIfOnline(context, ref);
  }

  @override
  Widget build(BuildContext context) {
    final cats = Catalog.current.byReportOrder;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Capture photos'),
        actions: [
          if (_saved > 0)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Center(
                child: Pill('$_saved saved', icon: Icons.check, bg: AppColors.successContainer, fg: AppColors.onSuccessContainer),
              ),
            ),
          TextButton(style: TextButton.styleFrom(foregroundColor: Colors.white), onPressed: _busy ? null : _finish, child: const Text('Done')),
        ],
      ),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 140),
            children: [
              Text('Category', style: AppText.labelLg),
              const SizedBox(height: 8),
              SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: cats.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => ChoiceChip(
                    key: ValueKey('cat-${cats[i].id}'),
                    avatar: Icon(categoryIcon(cats[i].id), size: 18),
                    label: Text(cats[i].label),
                    selected: cats[i].id == _category,
                    onSelected: (_) => setState(() {
                      _category = cats[i].id;
                      _sub = null;
                    }),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('Subcategory (optional)', style: AppText.labelLg),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final s in _cat.subcategories) ChoiceChip(label: Text(s.label), selected: _sub == s.id, onSelected: (v) => setState(() => _sub = v ? s.id : null))],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      key: const ValueKey('floor'),
                      initialValue: _floor,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Floor (optional)'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('—')),
                        for (final f in Catalog.current.floors) DropdownMenuItem(value: f.id, child: Text(f.label)),
                      ],
                      onChanged: (v) => setState(() => _floor = v),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _room,
                      maxLength: 80,
                      decoration: const InputDecoration(labelText: 'Room (optional)', counterText: ''),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _caption,
                maxLength: 300,
                decoration: const InputDecoration(labelText: 'Caption (optional)'),
              ),
              if (_shot != null) ...[const SizedBox(height: 8), _Preview(shot: _shot!)],
            ],
          ),
          if (_progress != null)
            Positioned.fill(
              child: ColoredBox(
                color: const Color(0x991D2024),
                child: Center(
                  child: Card(
                    color: Colors.white,
                    margin: const EdgeInsets.all(32),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const IconCircle(Icons.photo_library_outlined, size: 56),
                          const SizedBox(height: 14),
                          Text(_progress!, key: const ValueKey('import-progress'), textAlign: TextAlign.center, style: AppText.titleMd),
                          const SizedBox(height: 12),
                          const ClipRRect(borderRadius: BorderRadius.all(Radius.circular(8)), child: LinearProgressIndicator(minHeight: 8)),
                          const SizedBox(height: 10),
                          const Text('Reading photo place & time…', textAlign: TextAlign.center, style: AppText.bodyMd),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: GlassBar(
        bottom: true,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: SafeArea(
          top: false,
          child: _shot == null
              ? Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(onPressed: _busy ? null : _fromGallery, icon: const Icon(Icons.photo_library_outlined), label: const Text('Gallery')),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(key: const ValueKey('take-photo'), onPressed: _busy ? null : _capture, icon: const Icon(Icons.photo_camera), label: const Text('Take photo')),
                    ),
                  ],
                )
              : Row(
                  children: [
                    IconButton.outlined(tooltip: 'Retake', onPressed: _busy ? null : () => setState(() => _shot = null), icon: const Icon(Icons.refresh)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(key: const ValueKey('save-done'), onPressed: _busy ? null : () => _save(next: false), child: const Text('Save & Done')),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('save-next'),
                        onPressed: _busy ? null : () => _save(next: true),
                        child: const Text('Save & Next', maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.shot});
  final _Shot shot;
  @override
  Widget build(BuildContext context) => GlassCard(
    padding: const EdgeInsets.all(8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: Image.file(
              File(shot.file.path),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.surfaceHigh),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Icon(
              shot.locating
                  ? Icons.gps_not_fixed
                  : shot.lat != null
                  ? Icons.gps_fixed
                  : Icons.gps_off,
              size: 16,
              color: shot.lat != null ? AppColors.success : AppColors.textMuted,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                shot.locating
                    ? 'Getting location…'
                    : shot.lat != null
                    ? '${formatLatLng(shot.lat, shot.lng)} · ±${shot.accuracy?.toStringAsFixed(0) ?? '?'} m'
                    : 'No location: ${shot.locationError ?? 'unavailable'}',
                style: AppText.labelMd,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Review of externally captured photos before import: what each file's EXIF says.
class ImportReviewSheet extends ConsumerWidget {
  const ImportReviewSheet({super.key, required this.caseId, required this.candidates, required this.categoryLabel});
  final String caseId;
  final List<ImportCandidate> candidates;
  final String categoryLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(caseProvider(caseId)).value;
    final verify = LocationVerificationService(ref.watch(locationRulesProvider));
    final withGps = candidates.where((x) => x.meta.hasLocation).length;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      builder: (_, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Import ${candidates.length} photo${candidates.length == 1 ? '' : 's'} to $categoryLabel', style: AppText.titleLg),
                Text('$withGps with GPS in EXIF · ${candidates.length - withGps} without. Photos without EXIF GPS are imported without a location (marked for manual review).', style: AppText.labelMd),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.all(16),
              children: [
                for (final cand in candidates)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 64,
                              height: 64,
                              child: Image.file(
                                File(cand.file.path),
                                fit: BoxFit.cover,
                                cacheWidth: 160,
                                errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.surfaceHigh),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (cand.meta.hasLocation) ...[
                                  Text(formatLatLng(cand.meta.latitude, cand.meta.longitude), style: const TextStyle(fontFamily: AppFonts.mono, fontSize: 12.5)),
                                  const Text('Source: Imported EXIF', style: AppText.labelMd),
                                ] else
                                  const Text(
                                    'GPS metadata unavailable',
                                    key: ValueKey('no-exif-gps'),
                                    style: TextStyle(color: AppColors.warning, fontWeight: FontWeight.w600),
                                  ),
                                Text(
                                  [
                                    cand.meta.capturedAt == null ? 'Capture time unknown' : 'Taken ${cand.meta.capturedAt!.toLocal().toString().substring(0, 16)}',
                                    cand.meta.cameraModel,
                                  ].whereType<String>().join(' · '),
                                  style: AppText.labelMd,
                                ),
                                if (cand.meta.hasLocation && c != null) ...[
                                  const SizedBox(height: 4),
                                  Builder(
                                    builder: (_) {
                                      final v = verify.verify(lat: cand.meta.latitude!, lng: cand.meta.longitude!, assignedLat: c.assignedLat, assignedLng: c.assignedLng);
                                      return VerificationBadge(v.result, distanceM: v.distanceM);
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                const Text('Reading coordinates printed on a photo (OCR) is not available in this version.', style: AppText.labelMd),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(key: const ValueKey('import-confirm'), onPressed: () => Navigator.pop(context, true), child: Text('Import ${candidates.length}')),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
