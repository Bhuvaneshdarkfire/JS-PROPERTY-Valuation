import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/theme.dart';
import 'drawing_controller.dart';
import 'drawing_model.dart';

String fmtNum(num v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');

/// Kind defaults used when a shape has no material (same as the server's SVG).
const _kindStyle = {
  ShapeKind.boundary: ('#DBEAFE', 0.35, 'none', '#2563EB', 2.5, 'property_boundary'),
  ShapeKind.room: ('#CCFBF1', 0.55, 'none', '#0D9488', 2.0, 'interior_wall'),
  ShapeKind.section: ('#FEF3C7', 0.55, 'none', '#D97706', 2.0, 'interior_wall'),
};

/// Effective look of a shape: explicit overrides › material › kind default.
class ShapeLook {
  ShapeLook(DShape s) {
    final k = _kindStyle[s.kind]!;
    final m = Catalog.current.material(s.material);
    fill = s.fillColor ?? m?.fill ?? k.$1;
    opacity = (s.fillOpacity ?? m?.opacity ?? k.$2).clamp(0.0, 1.0);
    pattern = Catalog.current.pattern(s.pattern ?? m?.pattern ?? k.$3);
    border = s.borderColor ?? m?.border ?? k.$4;
    borderWidth = s.borderWidth ?? m?.borderWidth ?? k.$5;
    lineStyle = Catalog.current.lineStyle(s.lineStyle ?? m?.lineStyle);
  }
  late final String fill, border;
  late final double opacity, borderWidth;
  late final FillPatternDef? pattern;
  late final LineStyleDef? lineStyle;
}

const _maxTiles = 1500;

/// Draws a pattern tile grid across [bounds] (caller clips to the shape).
void paintPattern(Canvas canvas, Rect bounds, FillPatternDef pat, Color color) {
  if (pat.tile.isEmpty) return;
  var size = pat.size;
  final cells = (bounds.width / size + 1) * (bounds.height / size + 1);
  if (cells > _maxTiles) size *= math.sqrt(cells / _maxTiles);
  final k = size / pat.size;
  final stroke = Paint()
    ..color = color.withValues(alpha: 0.55)
    ..strokeWidth = 0.8
    ..style = PaintingStyle.stroke;
  final fill = Paint()..color = color.withValues(alpha: 0.55);
  double n(Object v) => (v as num).toDouble();
  for (var ty = (bounds.top / size).floorToDouble() * size; ty < bounds.bottom; ty += size) {
    for (var tx = (bounds.left / size).floorToDouble() * size; tx < bounds.right; tx += size) {
      for (final t in pat.tile) {
        switch (t[0]) {
          case 'l':
            canvas.drawLine(Offset(tx + n(t[1]) * k, ty + n(t[2]) * k), Offset(tx + n(t[3]) * k, ty + n(t[4]) * k), stroke);
          case 'c':
            canvas.drawCircle(Offset(tx + n(t[1]) * k, ty + n(t[2]) * k), n(t[3]) * k, fill);
          case 'p':
            final path = Path()..moveTo(tx + n(t[1]) * k, ty + n(t[2]) * k);
            for (var i = 3; i + 1 < t.length; i += 2) {
              path.lineTo(tx + n(t[i]) * k, ty + n(t[i + 1]) * k);
            }
            canvas.drawPath(path, stroke);
        }
      }
    }
  }
}

/// Straight line with an optional dash pattern (Canvas has no native dashes).
void drawStyledLine(Canvas canvas, Offset a, Offset b, Paint paint, List<double>? dash) {
  if (dash == null || dash.isEmpty) {
    canvas.drawLine(a, b, paint);
    return;
  }
  final total = (b - a).distance;
  if (total == 0) return;
  final dir = (b - a) / total;
  var pos = 0.0;
  var i = 0;
  while (pos < total) {
    final len = dash[i % dash.length];
    if (i.isEven) canvas.drawLine(a + dir * pos, a + dir * math.min(pos + len, total), paint);
    pos += len;
    i++;
  }
}

/// Paints a catalogue symbol centred at the origin in a unit box (-1..1).
void paintSymbolParts(Canvas canvas, SymbolDef def, double half, {Color? override}) {
  final color = override ?? hexColor(def.color);
  final stroke = Paint()
    ..color = color
    ..strokeWidth = 1.6
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  final fill = Paint()..color = color;
  double n(Object v) => (v as num).toDouble() * half;
  for (final p in def.parts) {
    switch (p[0]) {
      case 'l':
        canvas.drawLine(Offset(n(p[1]), n(p[2])), Offset(n(p[3]), n(p[4])), stroke);
      case 'r':
        canvas.drawRect(Rect.fromLTWH(n(p[1]), n(p[2]), n(p[3]), n(p[4])), stroke);
      case 'c':
        canvas.drawCircle(Offset(n(p[1]), n(p[2])), n(p[3]), stroke);
      case 'f':
        final path = Path()..moveTo(n(p[1]), n(p[2]));
        for (var i = 3; i + 1 < p.length; i += 2) {
          path.lineTo(n(p[i]), n(p[i + 1]));
        }
        canvas.drawPath(path..close(), fill);
      case 'a':
        final r = n(p[3]);
        canvas.drawArc(Rect.fromCircle(center: Offset(n(p[1]), n(p[2])), radius: r), (p[4] as num) * math.pi / 180, (p[5] as num) * math.pi / 180, false, stroke);
      case 't':
        final tp = TextPainter(
          text: TextSpan(text: p[3] as String, style: TextStyle(fontFamily: AppFonts.body, fontSize: 0.7 * half, fontWeight: FontWeight.w700, color: color)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(n(p[1]), n(p[2])) - Offset(tp.width / 2, tp.height / 2));
    }
  }
}

/// Renders a drawing. Used by the editor (with selection, preview and guides) and for exports.
class DrawingPainter extends CustomPainter {
  DrawingPainter(this.doc, {this.selection, this.chain = const [], this.showGrid = true, this.preview, this.previewFrom, this.previewCrosses = false, this.viewScale = 1, this.repaintKey});

  final DrawingDoc doc;
  final Selection? selection;
  final List<String> chain;
  final bool showGrid;
  final SnapResult? preview;
  final Offset? previewFrom;
  final bool previewCrosses;
  final double viewScale;
  final Object? repaintKey;

  bool _sel(SelectionType t, String id) => selection?.type == t && selection!.id == id;

  @override
  void paint(Canvas canvas, Size size) {
    if (showGrid) _grid(canvas, size);
    final px = 1 / viewScale; // one screen pixel in scene units

    // Edge styling: the style of a shape a segment belongs to.
    final edgeLook = <String, ShapeLook>{};
    for (final s in doc.shapes) {
      final look = ShapeLook(s);
      final ids = s.pointIds;
      for (var i = 0; i < ids.length; i++) {
        final j = (i + 1) % ids.length;
        if (!s.closed && j == 0) break;
        edgeLook[([ids[i], ids[j]]..sort()).join('|')] = look;
      }
    }

    for (final s in doc.shapes) {
      final pts = doc.shapeOffsets(s);
      if (pts.length < 3) continue;
      final look = ShapeLook(s);
      final path = Path()..addPolygon(pts, s.closed);
      if (s.closed) {
        if (look.opacity > 0) canvas.drawPath(path, Paint()..color = hexColor(look.fill, look.opacity));
        if (look.pattern != null && look.pattern!.tile.isNotEmpty) {
          canvas.save();
          canvas.clipPath(path);
          paintPattern(canvas, path.getBounds(), look.pattern!, hexColor(look.border));
          canvas.restore();
        }
        if (polygonSelfIntersects(pts)) {
          canvas.drawPath(path, Paint()
            ..color = AppColors.danger
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3 * px);
        }
      }
      if (_sel(SelectionType.shape, s.id)) canvas.drawPath(path, Paint()..color = const Color(0x33D03B24));
    }

    for (final s in doc.segments) {
      final a = doc.point(s.a)?.offset, b = doc.point(s.b)?.offset;
      if (a == null || b == null) continue;
      final selected = _sel(SelectionType.segment, s.id);
      final isScale = doc.scale?.referenceSegmentId == s.id;
      final own = Catalog.current.lineStyle(s.style);
      final look = edgeLook[([s.a, s.b]..sort()).join('|')];
      final ls = own ?? look?.lineStyle;
      final color = selected ? AppColors.vermilion : isScale ? AppColors.onPrimaryContainer : hexColor(own?.color ?? ls?.color ?? look?.border ?? '#2563EB');
      final width = selected ? 4.0 : own?.width ?? ls?.width ?? look?.borderWidth ?? 2.5;
      drawStyledLine(canvas, a, b, Paint()
        ..color = color
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round, ls?.dash);
      final label = [if (s.label?.isNotEmpty == true) s.label!, if (s.length != null) doc.fmtLength(s.length!)].join(' · ');
      if (label.isNotEmpty) _edgeLabel(canvas, label, a, b, s.labelOffset, s.length == null ? AppColors.textMuted : AppColors.navy);
    }

    for (final s in doc.shapes) {
      final pts = doc.shapeOffsets(s);
      if (pts.length < 3) continue;
      final area = doc.areaOf(s);
      final text = [
        if (s.label?.isNotEmpty == true) s.label!,
        if (area.area != null) doc.fmtArea(area.area!),
        if (area.selfIntersecting) 'Outline crosses itself',
      ].join('\n');
      final c = pts.fold(Offset.zero, (t, p) => t + p) / pts.length.toDouble() + (s.labelOffset ?? Offset.zero);
      if (text.isNotEmpty) _text(canvas, text, c, TextStyle(fontFamily: AppFonts.body, color: area.selfIntersecting ? AppColors.danger : AppColors.onPrimaryContainer, fontSize: 13, fontWeight: FontWeight.w600, backgroundColor: const Color(0x99FFFFFF)), center: true);
    }

    for (final y in doc.symbols) {
      final def = Catalog.current.symbol(y.type);
      if (def == null) continue;
      final selected = _sel(SelectionType.symbol, y.id);
      canvas.save();
      canvas.translate(y.x, y.y);
      canvas.rotate(y.rotation * math.pi / 180);
      if (selected) {
        canvas.drawRect(Rect.fromCircle(center: Offset.zero, radius: y.size / 2 + 4 * px), Paint()
          ..color = AppColors.vermilion
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5 * px);
      }
      paintSymbolParts(canvas, def, y.size / 2);
      canvas.restore();
      if (y.label?.isNotEmpty == true) _text(canvas, y.label!, Offset(y.x, y.y + y.size / 2 + 10), const TextStyle(fontFamily: AppFonts.body, color: AppColors.textMuted, fontSize: 11), center: true);
    }

    for (final p in doc.points) {
      final selected = _sel(SelectionType.point, p.id);
      final inChain = chain.contains(p.id);
      final r = (selected ? 9.0 : 6.0) * px; // constant size on screen
      canvas.drawCircle(p.offset, r, Paint()..color = selected ? AppColors.vermilion : (inChain ? AppColors.warning : AppColors.primary));
      canvas.drawCircle(p.offset, r, Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 * px);
    }

    for (final a in doc.annotations) {
      final selected = _sel(SelectionType.annotation, a.id);
      _text(canvas, a.text, Offset(a.x, a.y), TextStyle(fontFamily: AppFonts.body, color: selected ? AppColors.vermilion : (a.color != null ? hexColor(a.color!) : AppColors.onPrimaryContainer), fontSize: a.fontSize ?? 13, fontWeight: FontWeight.w600), center: true);
    }

    _previewLayer(canvas, px);
  }

  void _previewLayer(Canvas canvas, double px) {
    final p = preview;
    if (p == null) return;
    final guide = Paint()
      ..color = AppColors.vermilion.withValues(alpha: 0.8)
      ..strokeWidth = 1 * px;
    if (p.alignX != null) drawStyledLine(canvas, p.alignX!, p.position, guide, [6 * px, 4 * px]);
    if (p.alignY != null) drawStyledLine(canvas, p.alignY!, p.position, guide, [6 * px, 4 * px]);
    if (previewFrom != null) {
      drawStyledLine(canvas, previewFrom!, p.position, Paint()
        ..color = previewCrosses ? AppColors.danger : AppColors.primary
        ..strokeWidth = 2 * px
        ..strokeCap = StrokeCap.round, [8 * px, 6 * px]);
    }
    final ring = Paint()
      ..color = p.kind == null ? AppColors.primary : AppColors.vermilion
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * px;
    switch (p.kind) {
      case SnapKind.vertex:
        canvas.drawCircle(p.position, 12 * px, ring);
      case SnapKind.midpoint:
        canvas.drawPath(Path()..addPolygon([p.position + Offset(0, -10 * px), p.position + Offset(9 * px, 6 * px), p.position + Offset(-9 * px, 6 * px)], true), ring);
      case SnapKind.segment:
        canvas.drawRect(Rect.fromCircle(center: p.position, radius: 8 * px), ring);
      case SnapKind.grid:
        canvas.drawLine(p.position + Offset(-8 * px, 0), p.position + Offset(8 * px, 0), ring);
        canvas.drawLine(p.position + Offset(0, -8 * px), p.position + Offset(0, 8 * px), ring);
      case SnapKind.alignment:
      case null:
        canvas.drawCircle(p.position, 6 * px, ring);
    }
  }

  void _grid(Canvas canvas, Size size) {
    final minor = Paint()..color = const Color(0xFFEFECE6)..strokeWidth = 1;
    final major = Paint()..color = const Color(0xFFE0DBD1)..strokeWidth = 1;
    for (double x = 0; x <= size.width; x += 20) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), x % 100 == 0 ? major : minor);
    }
    for (double y = 0; y <= size.height; y += 20) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), y % 100 == 0 ? major : minor);
    }
  }

  void _edgeLabel(Canvas canvas, String text, Offset a, Offset b, Offset? offset, Color color) {
    final mid = (a + b) / 2 + (offset ?? Offset.zero);
    var angle = math.atan2(b.dy - a.dy, b.dx - a.dx);
    if (angle > math.pi / 2 || angle < -math.pi / 2) angle += math.pi;
    canvas.save();
    canvas.translate(mid.dx, mid.dy);
    canvas.rotate(angle);
    _text(canvas, text, Offset(0, offset == null ? -12 : 0), TextStyle(fontFamily: AppFonts.mono, color: color, fontSize: 12, fontWeight: FontWeight.w600, backgroundColor: const Color(0xCCFFFFFF)), center: true);
    canvas.restore();
  }

  void _text(Canvas canvas, String text, Offset at, TextStyle style, {bool center = false}) {
    final tp = TextPainter(text: TextSpan(text: text, style: style), textAlign: TextAlign.center, textDirection: TextDirection.ltr)..layout(maxWidth: 260);
    tp.paint(canvas, center ? at - Offset(tp.width / 2, tp.height / 2) : at);
  }

  @override
  bool shouldRepaint(DrawingPainter old) => true;
}

/// Renders the drawing (cropped to its content) to PNG bytes for the PDF report.
Future<Uint8List> exportPng(DrawingDoc doc, {double pixelRatio = 2}) async {
  final b = doc.bounds.inflate(60);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.scale(pixelRatio);
  canvas.drawRect(Rect.fromLTWH(0, 0, b.width, b.height), Paint()..color = Colors.white);
  canvas.translate(-b.left, -b.top);
  DrawingPainter(doc, showGrid: false).paint(canvas, b.size);
  final img = await recorder.endRecording().toImage((b.width * pixelRatio).ceil(), (b.height * pixelRatio).ceil());
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

/// Standalone SVG rendition of the drawing — the same output rules as the server's
/// drawing-svg.ts: only numbers, catalogue ids, validated #RRGGBB colours and escaped
/// text reach the markup (no scripts, handlers, links or embedded content).
String exportSvg(DrawingDoc doc) {
  final b = doc.bounds.inflate(60);
  String n(num v) => fmtNum((v * 100).round() / 100);
  String esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;').replaceAll("'", '&#39;');
  final colorRe = RegExp(r'^#[0-9A-Fa-f]{6}$');
  String col(String? c, String fallback) => c != null && colorRe.hasMatch(c) ? c : fallback;
  final defs = StringBuffer(), body = StringBuffer(), labels = StringBuffer();

  final edgeLook = <String, ShapeLook>{};
  var idx = 0;
  for (final s in doc.shapes) {
    final pts = doc.shapeOffsets(s);
    final look = ShapeLook(s);
    for (var i = 0; i < s.pointIds.length; i++) {
      final j = (i + 1) % s.pointIds.length;
      if (!s.closed && j == 0) break;
      edgeLook[([s.pointIds[i], s.pointIds[j]]..sort()).join('|')] = look;
    }
    if (pts.length < 3) continue;
    final poly = pts.map((p) => '${n(p.dx)},${n(p.dy)}').join(' ');
    if (s.closed) {
      if (look.opacity > 0) body.write('<polygon points="$poly" fill="${col(look.fill, '#DBEAFE')}" fill-opacity="${n(look.opacity)}" stroke="none"/>');
      final pat = look.pattern;
      if (pat != null && pat.tile.isNotEmpty) {
        defs.write('<clipPath id="clip$idx"><polygon points="$poly"/></clipPath>');
        body.write('<g clip-path="url(#clip$idx)"><path d="${_patternPath(pts, pat)}" fill="none" stroke="${col(look.border, '#2563EB')}" stroke-width="0.8" stroke-opacity="0.55"/></g>');
      }
    }
    final c = pts.fold(Offset.zero, (t, p) => t + p) / pts.length.toDouble() + (s.labelOffset ?? Offset.zero);
    final area = doc.areaOf(s).area;
    final label = [if (s.label?.isNotEmpty == true) s.label!, if (area != null) doc.fmtArea(area)].join(' - ');
    if (label.isNotEmpty) labels.write('<text x="${n(c.dx)}" y="${n(c.dy)}" text-anchor="middle" font-size="13" font-weight="bold" fill="#0F172A">${esc(label)}</text>');
    idx++;
  }
  for (final s in doc.segments) {
    final a = doc.point(s.a), c = doc.point(s.b);
    if (a == null || c == null) continue;
    final own = Catalog.current.lineStyle(s.style);
    final look = edgeLook[([s.a, s.b]..sort()).join('|')];
    final ls = own ?? look?.lineStyle;
    final stroke = col(own?.color ?? ls?.color ?? look?.border, '#1E3A8A');
    final width = own?.width ?? ls?.width ?? look?.borderWidth ?? 2.5;
    final dash = ls?.dash == null ? '' : ' stroke-dasharray="${ls!.dash!.map(n).join(' ')}"';
    body.write('<line x1="${n(a.x)}" y1="${n(a.y)}" x2="${n(c.x)}" y2="${n(c.y)}" stroke="$stroke" stroke-width="${n(width)}"$dash stroke-linecap="round"/>');
    final label = [if (s.label?.isNotEmpty == true) s.label!, if (s.length != null) doc.fmtLength(s.length!)].join(' · ');
    final o = s.labelOffset ?? Offset.zero;
    if (label.isNotEmpty) labels.write('<text x="${n((a.x + c.x) / 2 + o.dx)}" y="${n((a.y + c.y) / 2 - 6 + o.dy)}" text-anchor="middle" font-size="12" fill="#0F172A">${esc(label)}</text>');
  }
  for (final p in doc.points) {
    body.write('<circle cx="${n(p.x)}" cy="${n(p.y)}" r="3.5" fill="#2563EB"/>');
  }
  for (final y in doc.symbols) {
    final def = Catalog.current.symbol(y.type);
    if (def == null) continue;
    final half = (y.size / 2).clamp(0.5, 5000.0);
    final color = col(def.color, '#0F172A');
    body.write('<g transform="translate(${n(y.x)} ${n(y.y)}) rotate(${n(y.rotation)}) scale(${n(half)})" stroke="$color" stroke-width="${n(1.6 / half)}" fill="none">${_symbolSvg(def, color, n, esc)}</g>');
    if (y.label?.isNotEmpty == true) labels.write('<text x="${n(y.x)}" y="${n(y.y + half + 12)}" text-anchor="middle" font-size="11" fill="#334155">${esc(y.label!)}</text>');
  }
  for (final a in doc.annotations) {
    labels.write('<text x="${n(a.x)}" y="${n(a.y)}" text-anchor="middle" font-size="${n((a.fontSize ?? 14).clamp(6, 72))}" font-style="italic" fill="${col(a.color, '#B42318')}">${esc(a.text)}</text>');
  }
  final out = StringBuffer()
    ..write('<svg xmlns="http://www.w3.org/2000/svg" viewBox="${n(b.left)} ${n(b.top)} ${n(b.width)} ${n(b.height)}" width="${n(b.width)}" height="${n(b.height)}" font-family="sans-serif">')
    ..write('<rect x="${n(b.left)}" y="${n(b.top)}" width="${n(b.width)}" height="${n(b.height)}" fill="#ffffff"/>');
  if (defs.isNotEmpty) out.write('<defs>$defs</defs>');
  out
    ..write(body)
    ..write(labels)
    ..write('</svg>');
  return out.toString();
}

String _patternPath(List<Offset> pts, FillPatternDef pat) {
  final xs = pts.map((p) => p.dx), ys = pts.map((p) => p.dy);
  final x0 = xs.reduce(math.min), y0 = ys.reduce(math.min), x1 = xs.reduce(math.max), y1 = ys.reduce(math.max);
  var size = pat.size;
  final cells = ((x1 - x0) / size + 1) * ((y1 - y0) / size + 1);
  if (cells > _maxTiles) size *= math.sqrt(cells / _maxTiles);
  final k = size / pat.size;
  String n(num v) => fmtNum((v * 100).round() / 100);
  double v(Object o) => (o as num).toDouble();
  final out = StringBuffer();
  for (var ty = (y0 / size).floorToDouble() * size; ty < y1; ty += size) {
    for (var tx = (x0 / size).floorToDouble() * size; tx < x1; tx += size) {
      for (final t in pat.tile) {
        switch (t[0]) {
          case 'l':
            out.write('M${n(tx + v(t[1]) * k)} ${n(ty + v(t[2]) * k)}L${n(tx + v(t[3]) * k)} ${n(ty + v(t[4]) * k)}');
          case 'p':
            for (var i = 1; i + 1 < t.length; i += 2) {
              out.write('${i == 1 ? 'M' : 'L'}${n(tx + v(t[i]) * k)} ${n(ty + v(t[i + 1]) * k)}');
            }
          case 'c':
            final r = v(t[3]) * k;
            out.write('M${n(tx + v(t[1]) * k - r)} ${n(ty + v(t[2]) * k)}a${n(r)} ${n(r)} 0 1 0 ${n(2 * r)} 0a${n(r)} ${n(r)} 0 1 0 ${n(-2 * r)} 0');
        }
      }
    }
  }
  return out.toString();
}

String _symbolSvg(SymbolDef def, String color, String Function(num) n, String Function(String) esc) {
  double v(Object o) => (o as num).toDouble();
  final out = StringBuffer();
  for (final p in def.parts) {
    switch (p[0]) {
      case 'l':
        out.write('<line x1="${n(v(p[1]))}" y1="${n(v(p[2]))}" x2="${n(v(p[3]))}" y2="${n(v(p[4]))}"/>');
      case 'r':
        out.write('<rect x="${n(v(p[1]))}" y="${n(v(p[2]))}" width="${n(v(p[3]))}" height="${n(v(p[4]))}" fill="none"/>');
      case 'c':
        out.write('<circle cx="${n(v(p[1]))}" cy="${n(v(p[2]))}" r="${n(v(p[3]))}" fill="none"/>');
      case 'f':
        final pts = <String>[];
        for (var i = 1; i + 1 < p.length; i += 2) {
          pts.add('${n(v(p[i]))},${n(v(p[i + 1]))}');
        }
        out.write('<polygon points="${pts.join(' ')}" fill="$color"/>');
      case 'a':
        final cx = v(p[1]), cy = v(p[2]), r = v(p[3]), a0 = v(p[4]) * math.pi / 180, sweep = v(p[5]);
        final a1 = (v(p[4]) + sweep) * math.pi / 180;
        out.write('<path d="M${n(cx + r * math.cos(a0))} ${n(cy + r * math.sin(a0))}A${n(r)} ${n(r)} 0 ${sweep.abs() > 180 ? 1 : 0} ${sweep > 0 ? 1 : 0} ${n(cx + r * math.cos(a1))} ${n(cy + r * math.sin(a1))}" fill="none"/>');
      case 't':
        out.write('<text x="${n(v(p[1]))}" y="${n(v(p[2]) + 0.25)}" font-size="0.7" text-anchor="middle" fill="$color" stroke="none" font-weight="bold">${esc(p[3] as String)}</text>');
    }
  }
  return out.toString();
}
