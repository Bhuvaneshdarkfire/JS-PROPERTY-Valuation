import 'dart:io';

import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/catalog.dart';
import '../../core/db/local_store.dart' show PhotoTag;
import '../../core/db/working_case.dart';
import '../../core/location/geo.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/auth_image.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/glass.dart';
import '../cases/case_repository.dart';
import '../location/gps_camera_screen.dart';
import 'photo_capture_screen.dart';
import 'photo_location_sheet.dart';
import 'photo_model.dart';

enum PhotoView { categories, all }

/// Main capture path: the built-in GPS camera. The system camera / gallery import stays available.
/// [mode]: 'gps' opens the GPS camera, 'system' the phone camera / gallery screen; null asks.
Future<void> openCapture(BuildContext context, String caseId, {String? categoryId, String? mode}) async {
  final choice = mode ?? await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(key: const ValueKey('open-gps-camera'), leading: const IconCircle(Icons.camera_alt_outlined, bg: AppColors.vermilionTint, fg: AppColors.vermilion), title: const Text('GPS camera'), subtitle: const Text('Photo with place, time and map stamp'), onTap: () => Navigator.pop(c, 'gps')),
        ListTile(key: const ValueKey('open-system-camera'), leading: const IconCircle(Icons.photo_library_outlined), title: const Text('Phone camera / gallery'), subtitle: const Text('Use the phone camera, or add photos from the gallery (keeps their place & time)'), onTap: () => Navigator.pop(c, 'system')),
      ]),
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'gps') {
    final r = await openGpsCamera(context, caseId, categoryId: categoryId);
    // -1: the in-app camera could not start and the engineer chose the phone camera instead.
    if (r == -1 && context.mounted) await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PhotoCaptureScreen(caseId: caseId, categoryId: categoryId)));
  } else {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PhotoCaptureScreen(caseId: caseId, categoryId: categoryId)));
  }
}

class PhotosScreen extends ConsumerStatefulWidget {
  const PhotosScreen(this.caseId, {super.key});
  final String caseId;
  @override
  ConsumerState<PhotosScreen> createState() => _PhotosScreenState();
}

class _PhotosScreenState extends ConsumerState<PhotosScreen> {
  PhotoView _view = PhotoView.categories;
  String? _filter; // category filter in All Photos
  final _selected = <String>{};
  final _expanded = <String>{};

  bool get _selecting => _selected.isNotEmpty;

  void _toggle(PhotoItem p) => setState(() => _selected.contains(p.key) ? _selected.remove(p.key) : _selected.add(p.key));

  void _open(List<PhotoItem> list, PhotoItem p, WorkingCase c) {
    if (_selecting) return _toggle(p);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => PhotoViewer(caseId: c.id, photos: list, initial: list.indexOf(p))));
  }

  Future<void> _bulkMove(List<PhotoItem> all) async {
    final items = all.where((p) => _selected.contains(p.key)).toList();
    final tag = await showModalBottomSheet<PhotoTag>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => PhotoTagSheet(title: 'Move ${items.length} photo${items.length == 1 ? '' : 's'}', initial: items.length == 1 ? _tagOf(items.first) : null));
    if (tag == null || !mounted) return;
    if (await retagPhotos(context, ref, widget.caseId, items, tag)) setState(_selected.clear);
  }

  Future<void> _bulkDelete(List<PhotoItem> all) async {
    final items = all.where((p) => _selected.contains(p.key)).toList();
    if (!await confirm(context, 'Delete ${items.length} photo${items.length == 1 ? '' : 's'}?', 'Uploaded photos are removed from the case on the server; queued photos are removed from this device.', ok: 'Delete', destructive: true)) return;
    if (!mounted) return;
    if (await deletePhotos(context, ref, widget.caseId, items)) setState(_selected.clear);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(caseProvider(widget.caseId));
    final progress = ref.watch(uploadProgressProvider);
    final c = async.value;
    final editable = c?.editable == true;
    final all = c == null ? <PhotoItem>[] : photoItems(c);
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(_selected.clear);
      },
      child: Scaffold(
        appBar: _selecting
            ? AppBar(
                leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Cancel selection', onPressed: () => setState(_selected.clear)),
                title: Text('${_selected.length} selected'),
                actions: [
                  if (editable) IconButton(key: const ValueKey('bulk-move'), tooltip: 'Move to category', icon: const Icon(Icons.drive_file_move_outline), onPressed: () => _bulkMove(all)),
                  if (editable) IconButton(key: const ValueKey('bulk-delete'), tooltip: 'Delete', icon: const Icon(Icons.delete_outline), onPressed: () => _bulkDelete(all)),
                ],
              )
            : AppBar(
                title: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  const Text('Site Photos'),
                  if (c != null)
                    Builder(builder: (_) {
                      final left = photoSummary(all, c.photoRequirements).missing.fold<int>(0, (n, m) => n + (m.required - m.count));
                      return Text('${c.referenceNo} · ${left > 0 ? '$left photo${left == 1 ? '' : 's'} left' : '${all.length} added'}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.sand));
                    }),
                ]),
                actions: [
                Padding(padding: const EdgeInsets.only(right: 16), child: Pill('${all.length} added', bg: AppColors.vermilion, fg: Colors.white)),
              ]),
        bottomNavigationBar: editable && !_selecting
            ? StickyActionBar(
                child: FilledButton(
                  key: const ValueKey('photos-next-location'),
                  onPressed: () => context.push('/case/${widget.caseId}/location'),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: Text('Next: Check Location', maxLines: 1, overflow: TextOverflow.ellipsis)), SizedBox(width: 8), Icon(Icons.arrow_forward, size: 20)]),
                ),
              )
            : null,
        body: async.when(
          loading: () => const SkeletonList(),
          error: (e, _) => ErrorView(e),
          data: (c) {
            if (c == null) return const EmptyState(icon: Icons.search_off, title: 'Case not found');
            final req = c.photoRequirements;
            final summary = photoSummary(all, req);
            return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
              if (editable && !_selecting) ...[
                Row(children: [
                  Expanded(
                    flex: 3,
                    child: SizedBox(
                      height: 60,
                      child: FilledButton.icon(
                        key: const ValueKey('take-photo-gps'),
                        onPressed: () => openCapture(context, c.id, mode: 'gps'),
                        icon: const Icon(Icons.photo_camera, size: 26),
                        label: const Text('Take Photo'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: SizedBox(
                      height: 60,
                      child: OutlinedButton.icon(
                        key: const ValueKey('from-gallery'),
                        onPressed: () => openCapture(context, c.id, mode: 'system'),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Gallery', maxLines: 1),
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 12),
              ],
              _SummaryHeader(summary: summary, requirements: req),
              const SizedBox(height: 12),
              if (req.isNotEmpty || all.isNotEmpty) ...[
                SizedBox(
                  height: 40,
                  child: ListView(key: const ValueKey('photo-status-pills'), scrollDirection: Axis.horizontal, children: [
                    for (final st in categoryStatuses(all, req).where((x) => x.required > 0 || x.count > 0))
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          onPressed: () => setState(() {
                            _view = PhotoView.all;
                            _filter = st.count > 0 ? st.id : null;
                            if (st.count == 0 && editable) openCapture(context, c.id, categoryId: st.id == PhotoItem.unclassifiedId ? null : st.id);
                          }),
                          side: BorderSide.none,
                          shape: const StadiumBorder(),
                          backgroundColor: st.missing ? AppColors.vermilion : st.complete ? AppColors.successContainer : AppColors.sand,
                          label: Text(
                            st.required > 0 ? '${st.label} ${st.count}/${st.required} ${st.missing ? '!' : '✓'}' : '${st.label} ${st.count}',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: st.missing ? Colors.white : st.complete ? AppColors.onSuccessContainer : AppColors.graphite),
                          ),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 12),
              ],
              if (summary.missing.isNotEmpty) ...[
                Container(
                  key: const ValueKey('photos-missing-banner'),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(color: AppColors.errorContainer, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.danger.withValues(alpha: 0.3))),
                  child: Row(children: [
                    const Icon(Icons.warning_amber_rounded, color: AppColors.danger, size: 20),
                    const SizedBox(width: 8),
                    Expanded(child: Text([for (final m in summary.missing) '${m.required - m.count} ${m.label}'].join(' & ') + (summary.missing.length == 1 && summary.missing.first.required - summary.missing.first.count == 1 ? ' photo left' : ' photos left'), style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.onErrorContainer))),
                  ]),
                ),
                const SizedBox(height: 12),
              ],
              SegmentedButton<PhotoView>(
                segments: const [
                  ButtonSegment(value: PhotoView.categories, icon: Icon(Icons.folder_outlined), label: Text('Category View')),
                  ButtonSegment(value: PhotoView.all, icon: Icon(Icons.grid_view), label: Text('All Photos')),
                ],
                selected: {_view},
                onSelectionChanged: (v) => setState(() => _view = v.first),
              ),
              const SizedBox(height: 12),
              if (_view == PhotoView.categories)
                for (final s in categoryStatuses(all, req))
                  _CategoryCard(
                    status: s,
                    photos: all.where((p) => p.groupId == s.id).toList(),
                    expanded: _expanded.contains(s.id),
                    editable: editable,
                    selected: _selected,
                    progress: progress,
                    onExpand: () => setState(() => _expanded.contains(s.id) ? _expanded.remove(s.id) : _expanded.add(s.id)),
                    onCapture: () => openCapture(context, c.id, categoryId: s.id == PhotoItem.unclassifiedId ? null : s.id),
                    onTap: (list, p) => _open(list, p, c),
                    onLongPress: editable ? _toggle : null,
                  )
              else ...[
                SizedBox(
                  height: 40,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text('All (${all.length})'), selected: _filter == null, onSelected: (_) => setState(() => _filter = null))),
                    for (final s in categoryStatuses(all, req).where((s) => s.count > 0))
                      Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text('${s.label} (${s.count})'), selected: _filter == s.id, onSelected: (_) => setState(() => _filter = s.id))),
                  ]),
                ),
                const SizedBox(height: 12),
                if (all.isEmpty)
                  const EmptyState(icon: Icons.photo_camera_outlined, title: 'No photographs yet', message: 'Tap Capture to start with the front exterior.')
                else
                  Builder(builder: (_) {
                    final list = all.where((p) => _filter == null || p.groupId == _filter).toList();
                    return _Grid([
                      for (final p in list)
                        _Thumb(p, progress: progress[p.upload?.clientId], selected: _selected.contains(p.key), onTap: () => _open(list, p, c), onLongPress: editable ? () => _toggle(p) : null, showLabel: true),
                    ]);
                  }),
              ],
            ]);
          },
        ),
      ),
    );
  }
}

PhotoTag _tagOf(PhotoItem p) => PhotoTag(category: p.category, subcategory: p.subcategory, floor: p.floor, room: p.room);

/// Re-tags photos: queued ones locally (offline), uploaded ones on the server.
Future<bool> retagPhotos(BuildContext context, WidgetRef ref, String caseId, List<PhotoItem> items, PhotoTag tag) async {
  final repo = ref.read(caseRepositoryProvider);
  final cat = Catalog.current.category(tag.category)!;
  final pending = [for (final p in items) if (p.isPending) p.upload!.clientId];
  final server = [for (final p in items) if (!p.isPending) p.serverId!];
  if (pending.isNotEmpty) await repo.retagUploads(pending, tag, legacyCategory: cat.legacy);
  if (server.isNotEmpty) {
    try {
      await repo.retagAttachments(caseId, server, tag.toApi());
    } on ApiException catch (e) {
      if (context.mounted) showSnack(context, e.isNetwork ? 'Moving uploaded photos needs a connection. Queued photos were updated.' : e.message, error: true);
      return false;
    }
  }
  if (context.mounted) showSnack(context, 'Moved to ${cat.label}');
  return true;
}

Future<bool> deletePhotos(BuildContext context, WidgetRef ref, String caseId, List<PhotoItem> items) async {
  final repo = ref.read(caseRepositoryProvider);
  for (final p in items.where((p) => p.isPending)) {
    await repo.removeUpload(p.upload!.clientId);
    try {
      await File(p.upload!.filePath).delete();
    } catch (_) {}
  }
  final server = [for (final p in items) if (!p.isPending) p.serverId!];
  if (server.isNotEmpty) {
    try {
      await repo.deleteAttachments(caseId, server);
    } on ApiException catch (e) {
      if (context.mounted) showSnack(context, e.isNetwork ? 'Deleting uploaded photos needs a connection.' : e.message, error: true);
      return false;
    }
  }
  return true;
}

class _SummaryHeader extends StatelessWidget {
  const _SummaryHeader({required this.summary, required this.requirements});
  final PhotoSummary summary;
  final Map<String, int> requirements;
  @override
  Widget build(BuildContext context) {
    final total = Catalog.current.photoCategories.length;
    return GlassCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _Stat('${summary.total}', 'Photos'),
          _Stat('${summary.categoriesCovered}/$total', 'Groups'),
          _Stat('${summary.pending}', 'Waiting to send', color: summary.pending > 0 ? AppColors.warning : null),
        ]),
        const SizedBox(height: 12),
        ProgressTrack(total == 0 ? 0 : summary.categoriesCovered / total),
        const SizedBox(height: 10),
        if (summary.missing.isNotEmpty)
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final m in summary.missing) Pill('${m.label} ${m.count}/${m.required}', icon: Icons.error_outline, bg: AppColors.errorContainer, fg: AppColors.danger),
          ])
        else
          Text(
            requirements.isEmpty ? 'At least one photo is needed to send the case. Cover as many groups as apply.' : 'All needed photos are added ✓',
            style: AppText.labelMd,
          ),
      ]),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label, {this.color});
  final String value, label;
  final Color? color;
  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: AppText.headlineMd.copyWith(color: color ?? AppColors.ink)),
          Text(label, style: AppText.labelMd, maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
      );
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.status,
    required this.photos,
    required this.expanded,
    required this.editable,
    required this.selected,
    required this.progress,
    required this.onExpand,
    required this.onCapture,
    required this.onTap,
    required this.onLongPress,
  });
  final CategoryStatus status;
  final List<PhotoItem> photos;
  final bool expanded, editable;
  final Set<String> selected;
  final Map<String, double> progress;
  final VoidCallback onExpand, onCapture;
  final void Function(List<PhotoItem>, PhotoItem) onTap;
  final void Function(PhotoItem)? onLongPress;

  @override
  Widget build(BuildContext context) {
    final unclassified = status.id == PhotoItem.unclassifiedId;
    final shown = expanded ? photos : photos.take(6).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            IconCircle(status.complete ? Icons.check_rounded : categoryIcon(status.id), size: 44, bg: status.complete ? AppColors.successContainer : status.missing ? AppColors.errorContainer : AppColors.sand, fg: status.complete ? AppColors.success : status.missing ? AppColors.danger : AppColors.graphite),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(status.label, style: AppText.titleMd, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(
                  status.required > 0 ? '${status.count} of ${status.required} required' : unclassified ? '${status.count} older photo${status.count == 1 ? '' : 's'} – long-press to classify' : '${status.count} photo${status.count == 1 ? '' : 's'}',
                  style: AppText.labelMd.copyWith(color: status.missing ? AppColors.danger : status.complete ? AppColors.success : null, fontWeight: status.missing || status.complete ? FontWeight.w700 : null),
                ),
              ]),
            ),
            if (editable && !unclassified) IconButton(key: ValueKey('capture-${status.id}'), tooltip: 'Capture ${status.label}', icon: const Icon(Icons.add_a_photo_outlined, color: AppColors.vermilion), onPressed: onCapture),
          ]),
          if (photos.isNotEmpty || (status.missing && editable)) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: _Grid([
                for (final p in shown) _Thumb(p, progress: progress[p.upload?.clientId], selected: selected.contains(p.key), onTap: () => onTap(photos, p), onLongPress: onLongPress == null ? null : () => onLongPress!(p)),
                if (status.missing && editable) _AddSlot(label: 'Add ${status.label}', onTap: onCapture),
              ]),
            ),
            if (photos.length > 6) TextButton(onPressed: onExpand, child: Text(expanded ? 'Show less' : 'Show all ${photos.length}')),
          ],
        ]),
      ),
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid(this.children);
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => GridView.count(
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        children: children,
      );
}

class PhotoImage extends StatelessWidget {
  const PhotoImage(this.p, {super.key, this.fit = BoxFit.cover, this.thumbnail = false});
  final PhotoItem p;
  final BoxFit fit;
  /// Grid tiles decode a small version: full camera photos (12+ MP each) exhaust memory and
  /// render as blank tiles on many phones.
  final bool thumbnail;
  @override
  Widget build(BuildContext context) {
    final w = thumbnail ? (MediaQuery.devicePixelRatioOf(context) * 160).round() : null;
    return p.isPending
        ? Image.file(File(p.upload!.filePath), fit: fit, cacheWidth: w, gaplessPlayback: true, errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.surfaceHigh, child: Icon(Icons.broken_image_outlined)))
        : AuthImage(p.serverId!, fit: fit, cacheWidth: w);
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb(this.p, {required this.progress, required this.selected, required this.onTap, required this.onLongPress, this.showLabel = false});
  final PhotoItem p;
  final double? progress;
  final bool selected, showLabel;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final u = p.upload;
    final failed = u?.state == 'failed';
    return GestureDetector(
      key: ValueKey('thumb-${p.key}'),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Stack(fit: StackFit.expand, children: [
        ClipRRect(borderRadius: BorderRadius.circular(10), child: Hero(tag: p.key, child: PhotoImage(p, thumbnail: true))),
        if (u != null || showLabel)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: const BoxDecoration(color: Color(0xB31D2024), borderRadius: BorderRadius.vertical(bottom: Radius.circular(10))),
              child: u?.state == 'uploading' && progress != null
                  ? LinearProgressIndicator(value: progress, minHeight: 4, color: AppColors.vermilion, backgroundColor: Colors.white24)
                  : Text(
                      u != null ? (failed ? 'Not sent' : 'Waiting to send') : (p.classified ? Catalog.current.category(p.category)!.label : Catalog.current.unclassifiedLabel),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontFamily: AppFonts.body, color: failed ? const Color(0xFFFFB4AB) : Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
            ),
          ),
        if (selected)
          DecoratedBox(
            decoration: BoxDecoration(color: const Color(0x55D03B24), border: Border.all(color: AppColors.primary, width: 3), borderRadius: BorderRadius.circular(10)),
            child: const Align(alignment: Alignment.topRight, child: Padding(padding: EdgeInsets.all(4), child: Icon(Icons.check_circle, color: Colors.white))),
          ),
      ]),
    );
  }
}

/// Classification picker used for single and bulk moves.
class PhotoTagSheet extends StatefulWidget {
  const PhotoTagSheet({super.key, required this.title, this.initial});
  final String title;
  final PhotoTag? initial;
  @override
  State<PhotoTagSheet> createState() => _PhotoTagSheetState();
}

class _PhotoTagSheetState extends State<PhotoTagSheet> {
  late String? _cat = Catalog.current.category(widget.initial?.category)?.id;
  late String? _sub = widget.initial?.subcategory;
  late String? _floor = widget.initial?.floor;
  late final _room = TextEditingController(text: widget.initial?.room ?? '');

  @override
  Widget build(BuildContext context) {
    final cat = Catalog.current.category(_cat);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.title, style: AppText.titleLg),
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in Catalog.current.byReportOrder)
              ChoiceChip(key: ValueKey('tag-${c.id}'), avatar: Icon(categoryIcon(c.id), size: 16), label: Text(c.label), selected: _cat == c.id, onSelected: (_) => setState(() {
                    _cat = c.id;
                    if (c.sub(_sub) == null) _sub = null;
                  })),
          ]),
          if (cat != null) ...[
            const SizedBox(height: 12),
            Text('Subcategory', style: AppText.labelLg),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final s in cat.subcategories) ChoiceChip(label: Text(s.label), selected: _sub == s.id, onSelected: (v) => setState(() => _sub = v ? s.id : null)),
            ]),
          ],
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String?>(
                initialValue: _floor,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Floor'),
                items: [const DropdownMenuItem(value: null, child: Text('—')), for (final f in Catalog.current.floors) DropdownMenuItem(value: f.id, child: Text(f.label))],
                onChanged: (v) => setState(() => _floor = v),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: TextField(controller: _room, maxLength: 80, decoration: const InputDecoration(labelText: 'Room', counterText: ''))),
          ]),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('tag-apply'),
            onPressed: _cat == null ? null : () => Navigator.pop(context, PhotoTag(category: _cat, subcategory: _sub, floor: _floor, room: _room.text.trim().isEmpty ? null : _room.text.trim())),
            child: const Text('Apply'),
          ),
        ]),
      ),
    );
  }
}

/// Full-screen viewer: swipe between photos, pinch to zoom, metadata and actions.
class PhotoViewer extends ConsumerStatefulWidget {
  const PhotoViewer({super.key, required this.caseId, required this.photos, this.initial = 0});
  final String caseId;
  final List<PhotoItem> photos;
  final int initial;
  @override
  ConsumerState<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends ConsumerState<PhotoViewer> {
  late final _page = PageController(initialPage: widget.initial);
  late int _index = widget.initial;
  bool _zoomed = false;
  final _controllers = <int, TransformationController>{};

  TransformationController _ctl(int i) => _controllers.putIfAbsent(i, TransformationController.new);

  @override
  void dispose() {
    _page.dispose();
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.photos[_index];
    final editable = ref.watch(caseProvider(widget.caseId)).value?.editable == true;
    final cat = Catalog.current.category(p.category);
    final when = p.capturedAt != null ? 'Captured ${fmtDateTime(p.capturedAt)}' : p.createdAt != null ? 'Uploaded ${fmtDateTime(p.createdAt)} (capture time unknown)' : 'Capture time unknown';
    final gps = p.latitude != null ? '${formatLatLng(p.latitude, p.longitude)}${p.gpsAccuracy != null ? ' ±${p.gpsAccuracy!.toStringAsFixed(0)} m' : ''}' : 'No GPS';
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${cat?.label ?? Catalog.current.unclassifiedLabel} · ${_index + 1}/${widget.photos.length}', style: const TextStyle(color: Colors.white, fontFamily: AppFonts.body, fontSize: 16)),
        actions: [
          IconButton(key: const ValueKey('photo-location'), tooltip: 'Location details', icon: const Icon(Icons.location_on_outlined), onPressed: () => showPhotoLocation(context, ref, widget.caseId, p)),
          if (editable)
            IconButton(
              tooltip: 'Change category',
              icon: const Icon(Icons.drive_file_move_outline),
              onPressed: () async {
                final tag = await showModalBottomSheet<PhotoTag>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => PhotoTagSheet(title: 'Classify photo', initial: _tagOf(p)));
                if (tag != null && context.mounted && await retagPhotos(context, ref, widget.caseId, [p], tag) && context.mounted) Navigator.pop(context);
              },
            ),
          if (editable)
            IconButton(
              tooltip: 'Delete photo',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (!await confirm(context, 'Delete photo?', p.isPending ? 'The queued photo will be removed from this device.' : 'The photo will be removed from this case on the server.', ok: 'Delete', destructive: true)) return;
                if (context.mounted && await deletePhotos(context, ref, widget.caseId, [p]) && context.mounted) Navigator.pop(context);
              },
            ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: PageView.builder(
            controller: _page,
            physics: _zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
            itemCount: widget.photos.length,
            onPageChanged: (i) => setState(() {
              _index = i;
              _zoomed = false;
              _ctl(i).value = Matrix4.identity();
            }),
            itemBuilder: (_, i) => InteractiveViewer(
              transformationController: _ctl(i),
              maxScale: 6,
              onInteractionEnd: (_) => setState(() => _zoomed = _ctl(i).value.getMaxScaleOnAxis() > 1.01),
              child: Center(child: Hero(tag: widget.photos[i].key, child: PhotoImage(widget.photos[i], fit: BoxFit.contain))),
            ),
          ),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          color: Colors.black,
          child: SafeArea(
            top: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (p.description.isNotEmpty) Text(p.description, style: const TextStyle(color: Colors.white, fontFamily: AppFonts.body, fontSize: 15, fontWeight: FontWeight.w600)),
              if (p.caption != null) Text(p.caption!, style: const TextStyle(color: Colors.white, fontFamily: AppFonts.body, fontSize: 14)),
              const SizedBox(height: 4),
              Text(
                [when, gps, if (p.captureSource != null) p.captureSource == 'CAMERA' ? 'Camera' : 'Gallery', if (p.sizeBytes != null) fmtBytes(p.sizeBytes!), if (p.isPending) 'Waiting upload'].join(' · '),
                style: const TextStyle(color: Color(0xFFC9CBCE), fontFamily: AppFonts.body, fontSize: 12),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Dashed vermilion tile showing a photo that is still needed.
class _AddSlot extends StatelessWidget {
  const _AddSlot({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: CustomPaint(
            painter: _DashedBorder(),
            child: Container(
              decoration: BoxDecoration(color: AppColors.vermilionTint, borderRadius: BorderRadius.circular(10)),
              padding: const EdgeInsets.all(6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.add_a_photo_outlined, color: AppColors.vermilion, size: 28),
                const SizedBox(height: 4),
                SizedBox(width: 90, child: Text(label, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.vermilion))),
              ]),
              ),
            ),
          ),
        ),
      );
}

class _DashedBorder extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10)));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = AppColors.vermilion;
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 10) {
        canvas.drawPath(m.extractPath(d, d + 6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
