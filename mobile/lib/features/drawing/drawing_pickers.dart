import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/theme.dart';
import 'drawing_controller.dart';
import 'drawing_model.dart';
import 'drawing_painter.dart';

/// Live preview of a material: the same fill, pattern and border the canvas uses.
class MaterialSwatch extends CustomPainter {
  MaterialSwatch(this.m);
  final MaterialDef m;
  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10));
    canvas.save();
    canvas.clipRRect(r);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    if (m.opacity > 0) canvas.drawRect(Offset.zero & size, Paint()..color = hexColor(m.fill, m.opacity));
    final pat = Catalog.current.pattern(m.pattern);
    if (pat != null) paintPattern(canvas, Offset.zero & size, pat, hexColor(m.border));
    canvas.restore();
    final ls = Catalog.current.lineStyle(m.lineStyle);
    final border = Paint()
      ..color = hexColor(m.border)
      ..strokeWidth = m.borderWidth
      ..style = PaintingStyle.stroke;
    final d = m.borderWidth / 2;
    final rect = Rect.fromLTRB(d, d, size.width - d, size.height - d);
    for (final (a, b) in [(rect.topLeft, rect.topRight), (rect.topRight, rect.bottomRight), (rect.bottomRight, rect.bottomLeft), (rect.bottomLeft, rect.topLeft)]) {
      drawStyledLine(canvas, a, b, border, ls?.dash);
    }
  }

  @override
  bool shouldRepaint(MaterialSwatch old) => old.m.id != m.id;
}

class LineStyleSwatch extends CustomPainter {
  LineStyleSwatch(this.l);
  final LineStyleDef l;
  @override
  void paint(Canvas canvas, Size size) => drawStyledLine(
      canvas,
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      Paint()
        ..color = hexColor(l.color)
        ..strokeWidth = l.width.clamp(1, 4),
      l.dash?.map((d) => d * 0.6).toList());
  @override
  bool shouldRepaint(LineStyleSwatch old) => old.l.id != l.id;
}

class SymbolSwatch extends CustomPainter {
  SymbolSwatch(this.s);
  final SymbolDef s;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    paintSymbolParts(canvas, s, size.shortestSide * 0.38);
    canvas.restore();
  }

  @override
  bool shouldRepaint(SymbolSwatch old) => old.s.id != s.id;
}

Future<String?> pickMaterial(BuildContext context, String? current) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        builder: (_, scroll) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Texture & material', style: AppText.titleLg),
            const Text('Applied to closed shapes. Fills are for presentation only.', style: AppText.labelMd),
            const SizedBox(height: 12),
            Expanded(
              child: GridView.builder(
                controller: scroll,
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 110, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.8),
                itemCount: Catalog.current.materials.length,
                itemBuilder: (_, i) {
                  final m = Catalog.current.materials[i];
                  final sel = m.id == current;
                  return InkWell(
                    key: ValueKey('material-${m.id}'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => Navigator.pop(c, m.id),
                    child: Column(children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: sel ? AppColors.primary : AppColors.border, width: sel ? 3 : 1)),
                          padding: const EdgeInsets.all(4),
                          child: CustomPaint(painter: MaterialSwatch(m), child: const SizedBox.expand()),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(m.label, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: AppText.labelMd.copyWith(color: AppColors.ink)),
                    ]),
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    );

Future<String?> pickSymbol(BuildContext context, String? current) => showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Symbols', style: AppText.titleLg),
            const SizedBox(height: 12),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final s in Catalog.current.symbols)
                InkWell(
                  key: ValueKey('symbol-${s.id}'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.pop(c, s.id),
                  child: Container(
                    width: 84,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: s.id == current ? AppColors.primary : AppColors.border, width: s.id == current ? 2 : 1), color: Colors.white),
                    child: Column(children: [
                      SizedBox(width: 44, height: 44, child: CustomPaint(painter: SymbolSwatch(s))),
                      const SizedBox(height: 4),
                      Text(s.label, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: AppText.labelMd.copyWith(fontSize: 11, color: AppColors.ink)),
                    ]),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );

/// Display units only: stored measurements stay in the drawing's entry unit.
Future<(String?, String?)?> pickDisplayUnits(BuildContext context, DrawingDoc doc) {
  var len = doc.lengthDisplay ?? doc.unit;
  var area = doc.areaDisplay ?? doc.baseAreaUnit;
  return showModalBottomSheet<(String?, String?)>(
    context: context,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Measurement units', style: AppText.titleLg),
            Text('Lengths are entered in ${doc.lengthUnit}. These settings only change how values are shown.', style: AppText.labelMd),
            const SizedBox(height: 12),
            const Text('Length', style: AppText.labelLg),
            Wrap(spacing: 8, children: [
              for (final e in lengthDisplays.entries) ChoiceChip(label: Text(e.value), selected: len == e.key, onSelected: (_) => set(() => len = e.key)),
            ]),
            const SizedBox(height: 12),
            const Text('Area', style: AppText.labelLg),
            Wrap(spacing: 8, children: [
              for (final e in areaDisplays.entries) ChoiceChip(label: Text(e.value), selected: area == e.key, onSelected: (_) => set(() => area = e.key)),
            ]),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.pop(c, (len, area)), child: const Text('Apply')),
          ]),
        ),
      ),
    ),
  );
}

Future<void> showSnapSettings(BuildContext context, DrawingController ctl) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final s = ctl.snap;
          Widget sw(String label, String sub, bool v, void Function(bool) on) =>
              SwitchListTile(title: Text(label), subtitle: Text(sub), value: v, onChanged: s.enabled || label == 'Snapping' ? (x) => set(() => on(x)) : null);
          return SafeArea(
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                sw('Snapping', 'Master switch', s.enabled, (x) => s.enabled = x),
                const Divider(),
                sw('Corners & endpoints', 'Join existing points', s.vertex, (x) => s.vertex = x),
                sw('Midpoints', 'Middle of a wall', s.midpoint, (x) => s.midpoint = x),
                sw('On walls', 'Split a wall at a junction', s.segment, (x) => s.segment = x),
                sw('Alignment', 'Line up with other points', s.alignment, (x) => s.alignment = x),
                sw('Grid', 'Grid intersections', s.grid, (x) => s.grid = x),
              ]),
            ),
          );
        },
      ),
    );

/// Asks for a measured length. Returns (value) — value null clears the measurement.
Future<(double?,)?> askLength(BuildContext context, DrawingDoc doc, double? current) {
  final t = TextEditingController(text: current == null ? '' : fmtNum(current));
  String? error;
  return showDialog<(double?,)>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Measured length'),
        content: TextField(
          key: const ValueKey('length-input'),
          controller: t,
          autofocus: true,
          decoration: InputDecoration(suffixText: doc.lengthUnit, helperText: doc.unit == 'FT' ? "e.g. 12.5 or 12' 6\"" : 'e.g. 3.75', errorText: error),
        ),
        actions: [
          if (current != null) TextButton(onPressed: () => Navigator.pop(c, (null,)), child: const Text('Clear')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final v = parseLength(t.text, doc.unit);
              if (v == null || v <= 0 || v > 1e5) return set(() => error = 'Enter a valid positive length');
              Navigator.pop(c, (v,));
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
}
