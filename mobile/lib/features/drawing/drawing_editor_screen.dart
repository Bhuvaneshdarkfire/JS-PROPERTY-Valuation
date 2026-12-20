import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/catalog.dart';
import '../../core/db/local_store.dart';
import '../../core/db/working_case.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/glass.dart';
import '../cases/case_repository.dart';
import '../inspection/case_form_scaffold.dart';
import 'drawing_controller.dart';
import 'drawing_model.dart';
import 'drawing_painter.dart';
import 'drawing_pickers.dart';

class DrawingEditorScreen extends StatelessWidget {
  const DrawingEditorScreen(this.caseId, this.drawingId, {super.key});
  final String caseId;
  final String drawingId; // local id, or "new"

  @override
  Widget build(BuildContext context) => CaseLoader(
        caseId: caseId,
        title: 'Drawing',
        builder: (c) {
          final item = drawingId == 'new' ? null : c.drawings.where((d) => d['_localId'] == drawingId).firstOrNull;
          if (drawingId != 'new' && item == null) return Scaffold(appBar: AppBar(), body: const EmptyState(icon: Icons.search_off, title: 'Drawing not found'));
          return _Editor(c: c, item: item);
        },
      );
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({required this.c, this.item});
  final WorkingCase c;
  final Map<String, dynamic>? item;
  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  late final DrawingController ctl;
  late String _name;
  Map<String, dynamic>? _item; // the saved item (after the first save of a new drawing)
  double _scale = 1;
  Offset _offset = const Offset(40, 40);
  bool _grid = true;
  // gesture bookkeeping
  double _startScale = 1;
  Offset _startFocal = Offset.zero, _startOffset = Offset.zero;
  bool _transforming = false, _previewing = false;
  bool _saving = false;

  bool get _editable => widget.c.editable;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    _name = widget.item?['name'] ?? 'Drawing ${widget.c.drawings.length + 1}';
    ctl = DrawingController(DrawingDoc.fromJson(widget.item?['data'] as Map?));
    if (!_editable || widget.item != null) ctl.mode = EditorMode.select;
    ctl.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    final m = ctl.takeMessage();
    if (m != null) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? showSnack(context, m, error: true) : null);
  }

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  Offset _toScene(Offset local) => (local - _offset) / _scale;

  void _setView(double scale, Offset offset) => setState(() {
        _scale = scale;
        _offset = offset;
        ctl.viewScale = scale;
      });

  void _fit() {
    final size = context.size;
    if (size == null || ctl.doc.points.isEmpty) return;
    final b = ctl.doc.bounds.inflate(60);
    final s = math.min(size.width / b.width, (size.height - 220) / b.height).clamp(0.2, 4.0);
    _setView(s, Offset((size.width - b.width * s) / 2 - b.left * s, 20 - b.top * s));
  }

  void _reset() => _setView(1, const Offset(40, 40));

  void _zoom(double factor, [Offset? focal]) {
    final f = focal ?? (context.size!.center(Offset.zero));
    final scene = _toScene(f);
    final s = (_scale * factor).clamp(0.2, 6.0);
    _setView(s, f - scene * s);
  }

  // ───────── gestures ─────────
  void _beginTransform(Offset focal) {
    _transforming = true;
    _startScale = _scale;
    _startFocal = focal;
    _startOffset = _offset;
  }

  void _onScaleStart(ScaleStartDetails d) {
    if (d.pointerCount >= 2 || ctl.mode == EditorMode.pan || !_editable) {
      if (_previewing) ctl.cancelPreview();
      _previewing = false;
      return _beginTransform(d.localFocalPoint);
    }
    final s = _toScene(d.localFocalPoint);
    if (ctl.drawingMode) {
      // Drag to preview (with snapping), release to place.
      _previewing = true;
      ctl.previewAt(s.dx, s.dy);
    } else if (ctl.mode == EditorMode.select || ctl.mode == EditorMode.measure) {
      ctl.startDrag(s.dx, s.dy);
      if (!ctl.dragging) _beginTransform(d.localFocalPoint);
    } else {
      _beginTransform(d.localFocalPoint);
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (d.pointerCount >= 2 && _previewing) {
      ctl.cancelPreview();
      _previewing = false;
      _beginTransform(d.localFocalPoint);
    }
    if (_transforming) {
      final newScale = (_startScale * d.scale).clamp(0.2, 6.0);
      final sceneAtStart = (_startFocal - _startOffset) / _startScale;
      _setView(newScale, d.localFocalPoint - sceneAtStart * newScale);
    } else if (_previewing) {
      final s = _toScene(d.localFocalPoint);
      ctl.previewAt(s.dx, s.dy);
    } else if (ctl.dragging) {
      final s = _toScene(d.localFocalPoint);
      ctl.dragTo(s.dx, s.dy);
    }
  }

  void _onScaleEnd(ScaleEndDetails _) {
    if (_previewing) {
      _previewing = false;
      _onClosed(ctl.confirmPreview());
    }
    if (ctl.dragging) ctl.endDrag();
    _transforming = false;
  }

  Future<void> _onTap(TapUpDetails d) async {
    final s = _toScene(d.localPosition);
    if (!_editable) {
      if (ctl.mode == EditorMode.select) ctl.tap(s.dx, s.dy);
      return;
    }
    switch (ctl.mode) {
      case EditorMode.annotate:
        final text = await _askText('Add text', '');
        if (text != null && text.isNotEmpty) ctl.addAnnotation(s.dx, s.dy, text);
      case EditorMode.measure:
        ctl.tap(s.dx, s.dy);
        final sel = ctl.selection;
        if (sel?.type == SelectionType.segment) await _measure(sel!.id);
      case EditorMode.texture:
        if (ctl.hitShape(s.dx, s.dy) == null) showSnack(context, 'Tap inside a closed shape to apply the texture');
        ctl.tap(s.dx, s.dy);
      default:
        _onClosed(ctl.tap(s.dx, s.dy));
    }
  }

  void _onClosed(String? shapeId) {
    if (shapeId == null) return;
    HapticFeedback.mediumImpact();
    ctl.setMode(EditorMode.select);
    ctl.selection = Selection(SelectionType.shape, shapeId);
    setState(() {});
  }

  Future<void> _measure(String segmentId) async {
    final s = ctl.doc.segment(segmentId);
    if (s == null) return;
    final v = await askLength(context, ctl.doc, s.length);
    if (v == null) return;
    ctl.updateSegment(segmentId, length: v.$1, clearLength: v.$1 == null);
  }

  Future<String?> _askText(String title, String initial, {String hint = ''}) {
    final t = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(controller: t, autofocus: true, maxLength: 200, decoration: InputDecoration(hintText: hint)),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, t.text.trim()), child: const Text('OK'))],
      ),
    );
  }

  // ───────── tools ─────────
  Future<void> _tool(EditorMode m) async {
    if (m == EditorMode.texture) {
      final id = await pickMaterial(context, ctl.material);
      if (id == null) return;
      ctl.material = id;
      final sel = ctl.selection;
      if (sel?.type == SelectionType.shape) {
        ctl.applyMaterial(sel!.id, id);
        return;
      }
    }
    if (m == EditorMode.symbol) {
      if (!mounted) return;
      final id = await pickSymbol(context, ctl.symbolType);
      if (id == null) return;
      ctl.symbolType = id;
    }
    ctl.setMode(m);
  }

  // ───────── persistence ─────────
  Future<bool> _save({bool quiet = false}) async {
    if (!_editable) return true;
    setState(() => _saving = true);
    final repo = ref.read(caseRepositoryProvider);
    final dto = {'name': _name, 'data': ctl.doc.toJson()};
    if (_item == null) {
      final id = await repo.createItem(widget.c.id, Entity.drawing, dto);
      _item = {'_localId': id, '_state': 'pending'};
    } else {
      await repo.updateItem(widget.c.id, Entity.drawing, _item!, dto);
      _item = {..._item!, '_state': 'pending'};
    }
    ctl.markSaved();
    if (mounted) {
      setState(() => _saving = false);
      if (!quiet) showSnack(context, 'Drawing saved on device');
    }
    return true;
  }

  Future<File> _writeExport(String ext, List<int> bytes) async {
    final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'exports'));
    await dir.create(recursive: true);
    final safe = _name.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
    final f = File(p.join(dir.path, 'drawing_${safe}_${DateTime.now().millisecondsSinceEpoch}.$ext'));
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  Future<void> _menu(String action) async {
    switch (action) {
      case 'rename':
        final n = await _askText('Drawing name', _name);
        if (n != null && n.isNotEmpty) setState(() => _name = n);
        ctl.dirty = true;
      case 'unitFT':
      case 'unitM':
        final unit = action == 'unitFT' ? 'FT' : 'M';
        if (unit != ctl.doc.unit && ctl.doc.segments.any((s) => s.length != null)) {
          if (!await confirm(context, 'Change unit?', 'Existing measured lengths are not converted automatically. Re-check them after changing the unit.')) return;
        }
        ctl.setUnit(unit);
      case 'display':
        final r = await pickDisplayUnits(context, ctl.doc);
        if (r != null) ctl.setDisplay(length: r.$1, area: r.$2);
      case 'snap':
        await showSnapSettings(context, ctl);
        setState(() {});
      case 'pan':
        ctl.setMode(EditorMode.pan);
      case 'close':
        _onClosed(ctl.closeChain());
      case 'png':
        final f = await _writeExport('png', await exportPng(ctl.doc));
        await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'image/png')], subject: _name));
      case 'svg':
        final f = await _writeExport('svg', exportSvg(ctl.doc).codeUnits);
        await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'image/svg+xml')], subject: _name));
      case 'attach':
        await _save(quiet: true);
        final f = await _writeExport('png', await exportPng(ctl.doc));
        await ref.read(caseRepositoryProvider).queueUpload(
              caseId: widget.c.id,
              filePath: f.path,
              fileName: p.basename(f.path),
              mime: 'image/png',
              category: 'DRAWING_EXPORT',
              caption: _name,
              drawingLocalId: _item!['_localId'] as String,
              captureSource: 'DRAWING',
            );
        if (mounted) showSnack(context, 'Drawing image queued for the report');
      case 'delete':
        if (_item == null) {
          if (mounted) Navigator.pop(context);
          return;
        }
        if (!await confirm(context, 'Delete drawing?', '"$_name" will be removed.', ok: 'Delete', destructive: true)) return;
        await ref.read(caseRepositoryProvider).deleteItem(widget.c.id, Entity.drawing, _item!);
        ctl.markSaved();
        if (mounted) Navigator.pop(context);
    }
  }

  Future<void> _more() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_editable && ctl.canClose) ListTile(leading: const Icon(Icons.pentagon_outlined), title: const Text('Close shape'), onTap: () => Navigator.pop(c, 'close')),
            ListTile(leading: const Icon(Icons.pan_tool_outlined), title: const Text('Move view'), onTap: () => Navigator.pop(c, 'pan')),
            ListTile(leading: const Icon(Icons.straighten), title: const Text('Measurement units'), subtitle: Text('${lengthDisplays[ctl.doc.lengthDisplay ?? ctl.doc.unit]} · ${areaDisplays[ctl.doc.areaDisplay ?? ctl.doc.baseAreaUnit]}'), onTap: () => Navigator.pop(c, 'display')),
            ListTile(leading: const Icon(Icons.filter_center_focus), title: const Text('Snapping options'), onTap: () => Navigator.pop(c, 'snap')),
            if (_editable) ...[
              ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Rename drawing'), onTap: () => Navigator.pop(c, 'rename')),
              ListTile(
                leading: const Icon(Icons.swap_horiz),
                title: Text('Measured in ${ctl.doc.unit == 'FT' ? 'feet' : 'metres'}'),
                subtitle: Text('Switch entry unit to ${ctl.doc.unit == 'FT' ? 'metres' : 'feet'}'),
                onTap: () => Navigator.pop(c, ctl.doc.unit == 'FT' ? 'unitM' : 'unitFT'),
              ),
            ],
            ListTile(leading: const Icon(Icons.image_outlined), title: const Text('Share as PNG'), onTap: () => Navigator.pop(c, 'png')),
            ListTile(leading: const Icon(Icons.code), title: const Text('Share as SVG'), onTap: () => Navigator.pop(c, 'svg')),
            if (_editable) ListTile(leading: const Icon(Icons.attach_file), title: const Text('Attach image to report'), onTap: () => Navigator.pop(c, 'attach')),
            if (_editable) ListTile(leading: const Icon(Icons.delete_outline, color: AppColors.danger), title: const Text('Delete drawing', style: TextStyle(color: AppColors.danger)), onTap: () => Navigator.pop(c, 'delete')),
          ]),
        ),
      ),
    );
    if (action != null) await _menu(action);
  }

  // ───────── UI ─────────
  @override
  Widget build(BuildContext context) {
    final doc = ctl.doc;
    final total = doc.totalBoundaryArea;
    final showPanel = ctl.selection != null && (ctl.mode == EditorMode.select || ctl.mode == EditorMode.measure);
    return PopScope(
      canPop: !ctl.dirty || !_editable,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final choice = await showDialog<String>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Save drawing?'),
            content: const Text('You have unsaved changes.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, 'discard'), child: const Text('Discard')),
              FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('Save')),
            ],
          ),
        );
        if (choice == 'save') await _save(quiet: true);
        if (choice != null && context.mounted) {
          ctl.markSaved();
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        body: Column(children: [
          _TopBar(
            name: _name,
            caseRef: widget.c.referenceNo,
            editable: _editable,
            dirty: ctl.dirty,
            saving: _saving,
            ctl: ctl,
            onRename: () => _menu('rename'),
            onSave: () => _save(),
          ),
          Expanded(
            child: ClipRect(
              child: Stack(children: [
                Positioned.fill(
                  child: GestureDetector(
                    key: const ValueKey('drawing-canvas'),
                    behavior: HitTestBehavior.opaque,
                    onTapUp: _onTap,
                    onScaleStart: _onScaleStart,
                    onScaleUpdate: _onScaleUpdate,
                    onScaleEnd: _onScaleEnd,
                    child: CustomPaint(painter: _ViewportPainter(ctl, _scale, _offset, _grid)),
                  ),
                ),
                Positioned(
                  right: 12,
                  top: 12,
                  child: GlassCard(
                    radius: 14,
                    padding: const EdgeInsets.all(2),
                    child: Column(children: [
                      IconButton(tooltip: 'Zoom in', icon: const Icon(Icons.add), onPressed: () => _zoom(1.25)),
                      IconButton(tooltip: 'Zoom out', icon: const Icon(Icons.remove), onPressed: () => _zoom(0.8)),
                      IconButton(tooltip: 'Fit drawing to screen', icon: const Icon(Icons.fit_screen, color: AppColors.primary), onPressed: _fit),
                      IconButton(tooltip: 'Reset view', icon: const Icon(Icons.center_focus_strong_outlined), onPressed: _reset),
                      IconButton(tooltip: _grid ? 'Hide grid' : 'Show grid', isSelected: _grid, icon: const Icon(Icons.grid_off), selectedIcon: const Icon(Icons.grid_on, color: AppColors.primary), onPressed: () => setState(() => _grid = !_grid)),
                      GestureDetector(
                        onLongPress: () => _menu('snap'),
                        child: IconButton(
                          key: const ValueKey('snap-toggle'),
                          tooltip: ctl.snap.enabled ? 'Snapping on (long-press for options)' : 'Snapping off',
                          isSelected: ctl.snap.enabled,
                          icon: const Icon(Icons.filter_center_focus, color: AppColors.outline),
                          selectedIcon: const Icon(Icons.filter_center_focus, color: AppColors.primary),
                          onPressed: () => setState(() => ctl.snap.enabled = !ctl.snap.enabled),
                        ),
                      ),
                    ]),
                  ),
                ),
                Positioned(left: 12, right: 76, bottom: 12, child: _InfoBar(doc: doc, total: total, ctl: ctl)),
                if (ctl.chain.isNotEmpty)
                  Positioned(
                    left: 12,
                    top: 12,
                    child: Wrap(spacing: 8, children: [
                      FilledButton.tonalIcon(
                        onPressed: ctl.finishChain,
                        style: FilledButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.9), foregroundColor: AppColors.primary, minimumSize: const Size(0, 40)),
                        icon: const Icon(Icons.check),
                        label: const Text('Finish line'),
                      ),
                      if (ctl.canClose)
                        FilledButton.icon(
                          key: const ValueKey('close-shape'),
                          onPressed: () => _onClosed(ctl.closeChain()),
                          style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                          icon: const Icon(Icons.pentagon_outlined),
                          label: const Text('Close Shape'),
                        ),
                    ]),
                  ),
              ]),
            ),
          ),
          if (showPanel) _SelectionPanel(ctl: ctl, editable: _editable),
          if (_editable) _ModeBar(ctl: ctl, onTool: _tool, onMore: _more),
        ]),
      ),
    );
  }
}

class _ViewportPainter extends CustomPainter {
  _ViewportPainter(this.ctl, this.scale, this.offset, this.grid);
  final DrawingController ctl;
  final double scale;
  final Offset offset;
  final bool grid;

  @override
  void paint(Canvas canvas, Size size) {
    // Solid drawing surface; the frosted chrome floats above it.
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xF2FFFFFF));
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.scale(scale);
    if (grid) {
      final g = ctl.snap.gridSize;
      final tl = -offset / scale;
      final br = (Offset(size.width, size.height) - offset) / scale;
      final minor = Paint()..color = const Color(0xFFEFECE6)..strokeWidth = 1 / scale;
      final major = Paint()..color = const Color(0xFFE0DBD1)..strokeWidth = 1 / scale;
      for (var x = (tl.dx / g).floor() * g; x <= br.dx; x += g) {
        canvas.drawLine(Offset(x, tl.dy), Offset(x, br.dy), (x / g).round() % 5 == 0 ? major : minor);
      }
      for (var y = (tl.dy / g).floor() * g; y <= br.dy; y += g) {
        canvas.drawLine(Offset(tl.dx, y), Offset(br.dx, y), (y / g).round() % 5 == 0 ? major : minor);
      }
    }
    final from = ctl.chainLast == null ? null : ctl.doc.point(ctl.chainLast!)?.offset;
    DrawingPainter(ctl.doc, selection: ctl.selection, chain: List.of(ctl.chain), showGrid: false, preview: ctl.preview, previewFrom: ctl.mode == EditorMode.point ? null : from, previewCrosses: ctl.previewCrosses, viewScale: scale).paint(canvas, size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ViewportPainter old) => true;
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.name, required this.caseRef, required this.editable, required this.dirty, required this.saving, required this.ctl, required this.onRename, required this.onSave});
  final String name, caseRef;
  final bool editable, dirty, saving;
  final DrawingController ctl;
  final VoidCallback onRename, onSave;

  @override
  Widget build(BuildContext context) => GlassBar(
        bottom: true,
        padding: const EdgeInsets.fromLTRB(4, 4, 8, 6),
        child: SafeArea(
          bottom: false,
          child: Row(children: [
            const BackButton(),
            Expanded(
              child: InkWell(
                onTap: editable ? onRename : null,
                borderRadius: BorderRadius.circular(8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.titleMd),
                  Text(
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    '$caseRef · ${!editable ? 'Read-only' : saving ? 'Saving…' : dirty ? 'Unsaved changes' : 'Saved'}',
                    style: AppText.labelMd.copyWith(color: editable && dirty ? AppColors.warning : AppColors.textMuted),
                  ),
                ]),
              ),
            ),
            if (editable) ...[
              IconButton(tooltip: 'Undo', visualDensity: VisualDensity.compact, onPressed: ctl.canUndo ? ctl.undo : null, icon: const Icon(Icons.undo)),
              IconButton(tooltip: 'Redo', visualDensity: VisualDensity.compact, onPressed: ctl.canRedo ? ctl.redo : null, icon: const Icon(Icons.redo)),
              FilledButton.icon(
                onPressed: saving ? null : onSave,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 10)),
                icon: const Icon(Icons.save_outlined, size: 18),
                label: const Text('Save'),
              ),
            ],
          ]),
        ),
      );
}

class _InfoBar extends StatelessWidget {
  const _InfoBar({required this.doc, required this.total, required this.ctl});
  final DrawingDoc doc;
  final double? total;
  final DrawingController ctl;

  @override
  Widget build(BuildContext context) {
    final n = ctl.chain.length;
    final hint = switch (ctl.mode) {
      EditorMode.line || EditorMode.boundary || EditorMode.room => n == 0
          ? 'Tap, or drag and release, to place points. Points snap to corners, walls and the grid.'
          : n >= 3
              ? 'Keep adding walls, tap the first point or use Close Shape to finish.'
              : 'Keep adding walls. A dashed line previews the next wall.',
      EditorMode.point => 'Tap to place a point.',
      EditorMode.select => 'Tap to select. Drag points, symbols, labels or a selected shape to move them.',
      EditorMode.texture => 'Tap inside a closed shape to apply ${Catalog.current.material(ctl.material)?.label ?? 'the texture'}.',
      EditorMode.measure => 'Tap a wall to enter its measured length. Drag a selected label to move it.',
      EditorMode.symbol => 'Tap to place ${Catalog.current.symbol(ctl.symbolType)?.label.toLowerCase() ?? 'a symbol'}.',
      EditorMode.annotate => 'Tap where the text should go.',
      EditorMode.eraser => 'Tap an item to delete it (undo is available).',
      EditorMode.pan => 'Drag to move around, pinch to zoom.',
    };
    return GlassCard(
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('Entry: ${doc.lengthUnit}', style: AppText.labelMd.copyWith(color: AppColors.ink, fontWeight: FontWeight.w600)),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(doc.scale == null ? Icons.straighten : Icons.verified, size: 14, color: doc.scale == null ? AppColors.textMuted : AppColors.success),
            const SizedBox(width: 3),
            Text(doc.scale == null ? 'No scale' : 'Scale set', style: AppText.labelMd),
          ]),
          Text(total == null ? 'Total area: —' : 'Total: ${doc.fmtArea(total!)}', style: AppText.mono.copyWith(color: AppColors.onPrimaryContainer)),
        ]),
        const SizedBox(height: 2),
        Text(hint, style: AppText.labelMd),
      ]),
    );
  }
}

class _ModeBar extends StatelessWidget {
  const _ModeBar({required this.ctl, required this.onTool, required this.onMore});
  final DrawingController ctl;
  final ValueChanged<EditorMode> onTool;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    Widget tool(IconData icon, String label, EditorMode? m, {VoidCallback? onTap}) {
      final active = m != null && ctl.mode == m;
      final fg = active ? AppColors.onPrimaryContainer : AppColors.textMuted;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Semantics(
          button: true,
          selected: active,
          child: InkWell(
            key: ValueKey('tool-$label'),
            borderRadius: BorderRadius.circular(12),
            onTap: onTap ?? () => onTool(m!),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              constraints: const BoxConstraints(minHeight: 52, minWidth: 60),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(color: active ? AppColors.primaryContainer : Colors.transparent, borderRadius: BorderRadius.circular(12)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, color: fg, size: 22),
                const SizedBox(height: 2),
                Text(label, style: TextStyle(fontFamily: AppFonts.body, fontSize: 11.5, fontWeight: FontWeight.w500, color: fg)),
              ]),
            ),
          ),
        ),
      );
    }

    return GlassBar(
      top: true,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            tool(Icons.near_me_outlined, 'Select', EditorMode.select),
            tool(Icons.radio_button_checked, 'Point', EditorMode.point),
            tool(Icons.polyline_outlined, 'Line', EditorMode.line),
            tool(Icons.crop_square, 'Boundary', EditorMode.boundary),
            tool(Icons.meeting_room_outlined, 'Room', EditorMode.room),
            tool(Icons.texture, 'Texture', EditorMode.texture),
            tool(Icons.straighten, 'Measure', EditorMode.measure),
            tool(Icons.category_outlined, 'Symbols', EditorMode.symbol),
            tool(Icons.title, 'Text', EditorMode.annotate),
            tool(Icons.auto_fix_normal_outlined, 'Eraser', EditorMode.eraser),
            tool(Icons.more_horiz, 'More', null, onTap: onMore),
          ]),
        ),
      ),
    );
  }
}

/// Properties of the selected element.
class _SelectionPanel extends StatefulWidget {
  const _SelectionPanel({required this.ctl, required this.editable});
  final DrawingController ctl;
  final bool editable;
  @override
  State<_SelectionPanel> createState() => _SelectionPanelState();
}

class _SelectionPanelState extends State<_SelectionPanel> {
  final _a = TextEditingController(), _b = TextEditingController();
  String? _boundId;

  void _bind() {
    final sel = widget.ctl.selection!;
    if (_boundId == '${sel.type}:${sel.id}') return;
    _boundId = '${sel.type}:${sel.id}';
    final d = widget.ctl.doc;
    switch (sel.type) {
      case SelectionType.segment:
        final s = d.segment(sel.id);
        _a.text = s?.length == null ? '' : fmtNum(s!.length!);
        _b.text = s?.label ?? '';
      case SelectionType.shape:
        final s = d.shape(sel.id);
        _a.text = s?.manualArea == null ? '' : fmtNum(s!.manualArea!);
        _b.text = s?.label ?? '';
      case SelectionType.annotation:
        _b.text = d.annotations.where((a) => a.id == sel.id).firstOrNull?.text ?? '';
      case SelectionType.symbol:
        _b.text = d.symbol(sel.id)?.label ?? '';
      case SelectionType.point:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctl = widget.ctl;
    final sel = ctl.selection!;
    final d = ctl.doc;
    _bind();
    final ed = widget.editable;
    Widget body;
    String title, badge = '';
    switch (sel.type) {
      case SelectionType.segment:
        final s = d.segment(sel.id);
        if (s == null) return const SizedBox.shrink();
        final isScale = d.scale?.referenceSegmentId == s.id;
        title = [s.label?.isNotEmpty == true ? s.label! : 'Wall', if (s.length != null) d.fmtLength(s.length!)].join(' · ');
        badge = isScale ? 'Scale reference' : s.length == null ? 'Not measured' : 'Measured';
        body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: TextField(
                key: const ValueKey('seg-length'),
                controller: _a,
                enabled: ed,
                keyboardType: d.unit == 'FT' ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Measured length', helperText: d.unit == 'FT' ? "e.g. 12.5 or 12' 6\"" : null, suffixText: d.lengthUnit, isDense: true),
                onSubmitted: (_) => _applySegment(s),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: _b, enabled: ed, maxLength: 60, decoration: const InputDecoration(labelText: 'Wall label', isDense: true, counterText: ''), onSubmitted: (_) => _applySegment(s))),
          ]),
          if (ed) ...[
            const SizedBox(height: 6),
            DropdownButtonFormField<String?>(
              initialValue: s.style,
              isDense: true,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Line style', isDense: true),
              items: [
                const DropdownMenuItem(value: null, child: Text('From shape / default')),
                for (final l in Catalog.current.lineStyles) DropdownMenuItem(value: l.id, child: Row(children: [SizedBox(width: 36, height: 12, child: CustomPaint(painter: LineStyleSwatch(l))), const SizedBox(width: 8), Text(l.label)])),
              ],
              onChanged: (v) => ctl.updateSegment(s.id, style: v, clearStyle: v == null),
            ),
            Wrap(spacing: 0, children: [
              TextButton.icon(onPressed: () => _applySegment(s), icon: const Icon(Icons.check), label: const Text('Apply')),
              TextButton.icon(
                onPressed: isScale
                    ? ctl.clearScale
                    : () {
                        if (!_applySegment(s)) return;
                        if (!ctl.setScaleFrom(s.id)) showSnack(context, 'Enter the measured length first', error: true);
                      },
                icon: Icon(isScale ? Icons.link_off : Icons.straighten),
                label: Text(isScale ? 'Remove scale' : 'Use as scale'),
              ),
              TextButton.icon(onPressed: () => ctl.insertPointOn(s.id), icon: const Icon(Icons.add_circle_outline), label: const Text('Insert point')),
              if (s.labelOffset != null) TextButton.icon(onPressed: () => ctl.updateSegment(s.id, resetLabel: true), icon: const Icon(Icons.restart_alt), label: const Text('Reset label')),
              IconButton(tooltip: 'Delete wall', onPressed: ctl.deleteSelection, icon: const Icon(Icons.delete_outline, color: AppColors.danger)),
            ]),
          ],
        ]);
      case SelectionType.shape:
        final s = d.shape(sel.id);
        if (s == null) return const SizedBox.shrink();
        final area = d.areaOf(s);
        final src = switch (area.source) {
          AreaSource.manual => 'entered manually',
          AreaSource.scale => 'from validated scale',
          AreaSource.measuredEdges => 'from measured sides',
          null => area.selfIntersecting ? 'outline crosses itself' : 'enter area or set a scale',
        };
        title = s.label?.isNotEmpty == true ? s.label! : humanize(s.kind.name);
        badge = !s.closed ? 'Open outline' : switch (area.source) { AreaSource.manual => 'Manual area', AreaSource.scale => 'Area from scale', AreaSource.measuredEdges => 'Area from sides', null => 'No area yet' };
        final mat = Catalog.current.material(s.material);
        body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            DropdownButton<ShapeKind>(
              value: s.kind,
              onChanged: ed ? (k) => ctl.updateShape(s.id, kind: k) : null,
              items: [for (final k in ShapeKind.values) DropdownMenuItem(value: k, child: Text(humanize(k.name)))],
            ),
            const SizedBox(width: 12),
            Expanded(child: TextField(controller: _b, enabled: ed, maxLength: 80, decoration: const InputDecoration(labelText: 'Name (e.g. Hall, Plot)', isDense: true, counterText: ''), onSubmitted: (_) => _applyShape(s))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _a,
                enabled: ed,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: InputDecoration(labelText: 'Manual area (optional)', suffixText: d.areaUnit, isDense: true),
                onSubmitted: (_) => _applyShape(s),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(area.area == null ? 'Area: —\n($src)' : 'Area: ${d.fmtArea(area.area!)}\n($src)', style: TextStyle(fontFamily: AppFonts.body, fontSize: 12, color: area.selfIntersecting ? AppColors.danger : null))),
          ]),
          if (ed)
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              TextButton.icon(onPressed: () => _applyShape(s), icon: const Icon(Icons.check), label: const Text('Apply')),
              TextButton.icon(
                key: const ValueKey('shape-texture'),
                onPressed: () async {
                  final id = await pickMaterial(context, s.material ?? ctl.material);
                  if (id != null) ctl.applyMaterial(s.id, id);
                },
                icon: const Icon(Icons.texture),
                label: Text(mat?.label ?? 'Texture'),
              ),
              if (s.material != null) IconButton(tooltip: 'Remove texture', onPressed: () => ctl.clearMaterial(s.id), icon: const Icon(Icons.format_color_reset_outlined)),
              TextButton.icon(onPressed: () => ctl.duplicateShape(s.id), icon: const Icon(Icons.copy_all_outlined), label: const Text('Duplicate')),
              if (s.closed) TextButton.icon(onPressed: () => ctl.reopenShape(s.id), icon: const Icon(Icons.edit_road_outlined), label: const Text('Reopen')),
              IconButton(tooltip: 'Delete shape', onPressed: ctl.deleteSelection, icon: const Icon(Icons.delete_outline, color: AppColors.danger)),
            ]),
        ]);
      case SelectionType.annotation:
        title = 'Text label';
        body = Row(children: [
          Expanded(child: TextField(controller: _b, enabled: ed, maxLength: 200, decoration: const InputDecoration(labelText: 'Text', isDense: true, counterText: ''))),
          if (ed) IconButton(tooltip: 'Apply', onPressed: () => _b.text.trim().isEmpty ? null : ctl.updateAnnotation(sel.id, _b.text.trim()), icon: const Icon(Icons.check)),
          if (ed) IconButton(tooltip: 'Delete text', onPressed: ctl.deleteSelection, icon: const Icon(Icons.delete_outline, color: AppColors.danger)),
        ]);
      case SelectionType.symbol:
        final y = d.symbol(sel.id);
        if (y == null) return const SizedBox.shrink();
        title = Catalog.current.symbol(y.type)?.label ?? 'Symbol';
        badge = '${y.rotation.round()}°';
        body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            IconButton(tooltip: 'Rotate left', onPressed: ed ? () => ctl.updateSymbol(y.id, rotation: y.rotation - 15) : null, icon: const Icon(Icons.rotate_left)),
            IconButton(tooltip: 'Rotate right', onPressed: ed ? () => ctl.updateSymbol(y.id, rotation: y.rotation + 15) : null, icon: const Icon(Icons.rotate_right)),
            const Icon(Icons.photo_size_select_small, size: 18, color: AppColors.textMuted),
            Expanded(
              child: Slider(
                value: y.size.clamp(8, 200),
                min: 8,
                max: 200,
                label: 'Size',
                onChanged: ed ? (v) => ctl.updateSymbol(y.id, size: v) : null,
              ),
            ),
          ]),
          Row(children: [
            Expanded(child: TextField(controller: _b, enabled: ed, maxLength: 60, decoration: const InputDecoration(labelText: 'Label (optional)', isDense: true, counterText: ''), onSubmitted: (v) => ctl.updateSymbol(y.id, label: v.trim()))),
            if (ed) IconButton(tooltip: 'Apply', onPressed: () => ctl.updateSymbol(y.id, label: _b.text.trim()), icon: const Icon(Icons.check)),
            if (ed) IconButton(tooltip: 'Duplicate', onPressed: () => ctl.duplicateSymbol(y.id), icon: const Icon(Icons.copy_all_outlined)),
            if (ed) IconButton(tooltip: 'Delete symbol', onPressed: ctl.deleteSelection, icon: const Icon(Icons.delete_outline, color: AppColors.danger)),
          ]),
          Text('Symbols mark features only; their size is not a measurement.', style: AppText.labelMd),
        ]);
      case SelectionType.point:
        title = 'Point';
        body = Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
          const Text('Drag to move it.', style: AppText.bodyMd),
          if (ed) TextButton.icon(onPressed: () => ctl.continueFrom(sel.id), icon: const Icon(Icons.polyline_outlined), label: const Text('Continue drawing')),
          if (ed) TextButton.icon(onPressed: ctl.deleteSelection, icon: const Icon(Icons.delete_outline, color: AppColors.danger), label: const Text('Delete point')),
        ]);
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.42),
      child: GlassBar(
        top: true,
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(width: 10, height: 10, decoration: const BoxDecoration(color: AppColors.secondary, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.titleMd)),
              if (badge.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 8), child: Pill(badge, bg: AppColors.secondaryContainer, fg: AppColors.onSecondaryContainer)),
              IconButton(tooltip: 'Close', visualDensity: VisualDensity.compact, onPressed: () => setState(() => ctl.selection = null), icon: const Icon(Icons.close, size: 18)),
            ]),
            const SizedBox(height: 6),
            body,
          ]),
        ),
      ),
    );
  }

  bool _applySegment(DSegment s) {
    final raw = _a.text.trim();
    final v = parseLength(raw, widget.ctl.doc.unit);
    if (raw.isNotEmpty && (v == null || v <= 0 || v > 1e5)) {
      showSnack(context, 'Enter a valid positive length', error: true);
      return false;
    }
    widget.ctl.updateSegment(s.id, length: v, clearLength: v == null, label: _b.text.trim());
    return true;
  }

  void _applyShape(DShape s) {
    final v = double.tryParse(_a.text.trim());
    if (_a.text.trim().isNotEmpty && (v == null || v <= 0)) {
      showSnack(context, 'Enter a valid positive area', error: true);
      return;
    }
    widget.ctl.updateShape(s.id, label: _b.text.trim(), manualArea: v, clearManualArea: v == null);
  }
}
