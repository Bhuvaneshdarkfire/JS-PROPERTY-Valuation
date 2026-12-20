import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

/// Drawing document, schemaVersion 2 — identical to docs/drawing-format.md and
/// validated again by the server. Version 1 documents load unchanged (they simply
/// have no styling or symbols). Canvas coordinates are for layout only; physical
/// areas come from manual entry, a validated scale, or measured triangles.

enum ShapeKind { boundary, room, section }

enum AreaSource { manual, scale, measuredEdges }

const schemaVersion = 2;

class DPoint {
  const DPoint(this.id, this.x, this.y);
  final String id;
  final double x, y;
  Offset get offset => Offset(x, y);
  DPoint moved(double nx, double ny) => DPoint(id, nx, ny);
  Map<String, dynamic> toJson() => {'id': id, 'x': _r(x), 'y': _r(y)};
  static DPoint fromJson(Map j) => DPoint(j['id'], (j['x'] as num).toDouble(), (j['y'] as num).toDouble());
}

Map<String, double>? _offJson(Offset? o) => o == null || o == Offset.zero ? null : {'dx': _r(o.dx), 'dy': _r(o.dy)};
Offset? _offFrom(Object? j) => j is Map ? Offset((j['dx'] as num).toDouble(), (j['dy'] as num).toDouble()) : null;

class DSegment {
  const DSegment(this.id, this.a, this.b, {this.length, this.label, this.style, this.labelOffset});
  final String id, a, b;
  final double? length; // measured, in doc unit
  final String? label;
  final String? style; // line style id from the catalogue
  final Offset? labelOffset; // engineer-moved label position (layout only)
  DSegment copyWith({double? length, bool clearLength = false, String? label, String? style, bool clearStyle = false, Offset? labelOffset, String? a, String? b}) => DSegment(
        id, a ?? this.a, b ?? this.b,
        length: clearLength ? null : (length ?? this.length),
        label: label ?? this.label,
        style: clearStyle ? null : (style ?? this.style),
        labelOffset: labelOffset ?? this.labelOffset,
      );
  bool joins(String p, String q) => (a == p && b == q) || (a == q && b == p);
  Map<String, dynamic> toJson() => {
        'id': id, 'a': a, 'b': b,
        if (length != null) 'length': length,
        if (label != null && label!.isNotEmpty) 'label': label,
        if (style != null) 'style': style,
        if (_offJson(labelOffset) != null) 'labelOffset': _offJson(labelOffset),
      };
  static DSegment fromJson(Map j) => DSegment(j['id'], j['a'], j['b'],
      length: (j['length'] as num?)?.toDouble(), label: j['label'], style: j['style'], labelOffset: _offFrom(j['labelOffset']));
}

class DShape {
  const DShape(this.id, this.kind, this.pointIds,
      {this.closed = true, this.label, this.manualArea, this.material, this.fillColor, this.fillOpacity, this.pattern, this.borderColor, this.borderWidth, this.lineStyle, this.labelOffset});
  final String id;
  final ShapeKind kind;
  final List<String> pointIds;
  final bool closed;
  final String? label;
  final double? manualArea;
  // Styling (v2). Explicit values override the material, which overrides the kind default.
  final String? material, fillColor, pattern, borderColor, lineStyle;
  final double? fillOpacity, borderWidth;
  final Offset? labelOffset;

  DShape copyWith({
    ShapeKind? kind,
    String? label,
    double? manualArea,
    bool clearManualArea = false,
    List<String>? pointIds,
    bool? closed,
    String? material,
    bool clearStyle = false,
    String? fillColor,
    double? fillOpacity,
    String? pattern,
    String? borderColor,
    double? borderWidth,
    String? lineStyle,
    Offset? labelOffset,
  }) =>
      DShape(id, kind ?? this.kind, pointIds ?? this.pointIds,
          closed: closed ?? this.closed,
          label: label ?? this.label,
          manualArea: clearManualArea ? null : (manualArea ?? this.manualArea),
          material: clearStyle ? material : (material ?? this.material),
          fillColor: clearStyle ? fillColor : (fillColor ?? this.fillColor),
          fillOpacity: clearStyle ? fillOpacity : (fillOpacity ?? this.fillOpacity),
          pattern: clearStyle ? pattern : (pattern ?? this.pattern),
          borderColor: clearStyle ? borderColor : (borderColor ?? this.borderColor),
          borderWidth: clearStyle ? borderWidth : (borderWidth ?? this.borderWidth),
          lineStyle: clearStyle ? lineStyle : (lineStyle ?? this.lineStyle),
          labelOffset: labelOffset ?? this.labelOffset);

  Map<String, dynamic> toJson() => {
        'id': id, 'kind': kind.name, 'pointIds': pointIds, 'closed': closed,
        if (label != null && label!.isNotEmpty) 'label': label,
        if (manualArea != null) 'manualArea': manualArea,
        'material': ?material,
        'fillColor': ?fillColor,
        'fillOpacity': ?fillOpacity,
        'pattern': ?pattern,
        'borderColor': ?borderColor,
        'borderWidth': ?borderWidth,
        'lineStyle': ?lineStyle,
        if (_offJson(labelOffset) != null) 'labelOffset': _offJson(labelOffset),
      };
  static DShape fromJson(Map j) => DShape(j['id'], ShapeKind.values.byName(j['kind']), List<String>.from(j['pointIds']),
      closed: j['closed'] ?? true,
      label: j['label'],
      manualArea: (j['manualArea'] as num?)?.toDouble(),
      material: j['material'],
      fillColor: j['fillColor'],
      fillOpacity: (j['fillOpacity'] as num?)?.toDouble(),
      pattern: j['pattern'],
      borderColor: j['borderColor'],
      borderWidth: (j['borderWidth'] as num?)?.toDouble(),
      lineStyle: j['lineStyle'],
      labelOffset: _offFrom(j['labelOffset']));
}

class DAnnotation {
  const DAnnotation(this.id, this.x, this.y, this.text, {this.fontSize, this.color});
  final String id;
  final double x, y;
  final String text;
  final double? fontSize;
  final String? color;
  DAnnotation copyWith({double? x, double? y, String? text, double? fontSize}) => DAnnotation(id, x ?? this.x, y ?? this.y, text ?? this.text, fontSize: fontSize ?? this.fontSize, color: color);
  Map<String, dynamic> toJson() => {'id': id, 'x': _r(x), 'y': _r(y), 'text': text, 'fontSize': ?fontSize, 'color': ?color};
  static DAnnotation fromJson(Map j) =>
      DAnnotation(j['id'], (j['x'] as num).toDouble(), (j['y'] as num).toDouble(), j['text'], fontSize: (j['fontSize'] as num?)?.toDouble(), color: j['color']);
}

/// A catalogue symbol (door, tree, north arrow…) placed on the drawing. Annotation only:
/// a symbol's size is a layout size and never a physical dimension.
class DSymbol {
  const DSymbol(this.id, this.type, this.x, this.y, {this.rotation = 0, this.size = 30, this.label});
  final String id, type;
  final double x, y, rotation, size;
  final String? label;
  Offset get offset => Offset(x, y);
  DSymbol copyWith({double? x, double? y, double? rotation, double? size, String? label}) =>
      DSymbol(id, type, x ?? this.x, y ?? this.y, rotation: rotation ?? this.rotation, size: size ?? this.size, label: label ?? this.label);
  Map<String, dynamic> toJson() => {'id': id, 'type': type, 'x': _r(x), 'y': _r(y), 'rotation': _r(rotation), 'size': _r(size), if (label != null && label!.isNotEmpty) 'label': label};
  static DSymbol fromJson(Map j) => DSymbol(j['id'], j['type'], (j['x'] as num).toDouble(), (j['y'] as num).toDouble(),
      rotation: (j['rotation'] as num?)?.toDouble() ?? 0, size: (j['size'] as num?)?.toDouble() ?? 30, label: j['label']);
}

class DScale {
  const DScale(this.referenceSegmentId, this.pixelsPerUnit);
  final String referenceSegmentId;
  final double pixelsPerUnit;
  Map<String, dynamic> toJson() => {'referenceSegmentId': referenceSegmentId, 'pixelsPerUnit': pixelsPerUnit};
}

class ShapeArea {
  const ShapeArea(this.area, this.source, {this.selfIntersecting = false});
  final double? area;
  final AreaSource? source;
  final bool selfIntersecting;
}

double _r(double v) => (v * 100).roundToDouble() / 100;
double _round3(double v) => (v * 1000).roundToDouble() / 1000;

// ───────── unit display (display only; stored lengths stay in the doc unit) ─────────

const lengthDisplays = {'FT': 'Feet (ft)', 'IN': 'Inches (in)', 'FT_IN': 'Feet + inches', 'M': 'Metres (m)'};
const areaDisplays = {'SQFT': 'Square feet', 'SQM': 'Square metres', 'CENT': 'Cents', 'ACRE': 'Acres'};
const _ftPerM = 3.280839895;
const _sqftPer = {'SQFT': 1.0, 'SQM': _ftPerM * _ftPerM, 'CENT': 435.6, 'ACRE': 43560.0};
const _areaLabel = {'SQFT': 'sq ft', 'SQM': 'sq m', 'CENT': 'cents', 'ACRE': 'acres'};

String _trim(double v, int dp) {
  final s = v.toStringAsFixed(dp);
  return s.contains('.') ? s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '') : s;
}

/// Same output as backend formatLength().
String formatLength(double value, String unit, [String? display]) {
  final d = display ?? unit;
  final ft = unit == 'FT' ? value : value * _ftPerM;
  if (d == 'M') return '${_trim(unit == 'M' ? value : value / _ftPerM, 2)} m';
  if (d == 'IN') return '${_trim(ft * 12, 1)} in';
  if (d == 'FT_IN') {
    var whole = (ft + 1e-9).floor();
    var inches = ((ft - whole) * 12 * 2).round() / 2;
    if (inches >= 12) {
      whole += 1;
      inches -= 12;
    }
    return "$whole' ${_trim(inches, 1)}\"";
  }
  return '${_trim(ft, 2)} ft';
}

/// Same output as backend formatArea(). [from] is SQFT or SQM (the doc's area unit).
String formatArea(double value, String from, [String? display]) {
  final to = display ?? from;
  final v = value * _sqftPer[from]! / _sqftPer[to]!;
  return '${_trim(v, to == 'ACRE' ? 4 : to == 'CENT' ? 3 : 2)} ${_areaLabel[to]}';
}

/// Parses an engineer-entered length into the doc unit. Accepts plain numbers in the
/// doc unit, and for feet drawings also 12'6", 12 ft 6 in, 150in.
double? parseLength(String input, String unit) {
  final t = input.trim().toLowerCase().replaceAll('’', "'").replaceAll('”', '"');
  if (t.isEmpty) return null;
  final plain = double.tryParse(t);
  if (plain != null) return plain;
  double toUnit(double feet) => unit == 'FT' ? feet : feet / _ftPerM;
  final ftIn = RegExp(r"^(\d+(?:\.\d+)?)\s*(?:'|ft|feet)\s*(?:(\d+(?:\.\d+)?)\s*(?:\x22|in|inch|inches)?)?$").firstMatch(t);
  if (ftIn != null) return toUnit(double.parse(ftIn.group(1)!) + (double.tryParse(ftIn.group(2) ?? '') ?? 0) / 12);
  final inch = RegExp(r'^(\d+(?:\.\d+)?)\s*(?:"|in|inch|inches)$').firstMatch(t);
  if (inch != null) return toUnit(double.parse(inch.group(1)!) / 12);
  final m = RegExp(r'^(\d+(?:\.\d+)?)\s*(?:m|metre|metres|meter|meters)$').firstMatch(t);
  if (m != null) return unit == 'M' ? double.parse(m.group(1)!) : double.parse(m.group(1)!) * _ftPerM;
  return null;
}

class DrawingDoc {
  const DrawingDoc({
    this.unit = 'FT',
    this.points = const [],
    this.segments = const [],
    this.shapes = const [],
    this.annotations = const [],
    this.symbols = const [],
    this.lengthDisplay,
    this.areaDisplay,
    this.scale,
  });

  final String unit; // FT | M — unit of stored measured lengths
  final List<DPoint> points;
  final List<DSegment> segments;
  final List<DShape> shapes;
  final List<DAnnotation> annotations;
  final List<DSymbol> symbols;
  final String? lengthDisplay; // FT | IN | FT_IN | M
  final String? areaDisplay; // SQFT | SQM | CENT | ACRE
  final DScale? scale;

  String get baseAreaUnit => unit == 'FT' ? 'SQFT' : 'SQM';
  String get areaUnit => unit == 'FT' ? 'sq ft' : 'sq m';
  String get lengthUnit => unit == 'FT' ? 'ft' : 'm';
  String fmtLength(double v) => formatLength(v, unit, lengthDisplay);
  String fmtArea(double v) => formatArea(v, baseAreaUnit, areaDisplay);

  DrawingDoc copyWith({
    String? unit,
    List<DPoint>? points,
    List<DSegment>? segments,
    List<DShape>? shapes,
    List<DAnnotation>? annotations,
    List<DSymbol>? symbols,
    String? lengthDisplay,
    String? areaDisplay,
    DScale? scale,
    bool clearScale = false,
  }) =>
      _raw(
        unit: unit,
        points: points,
        segments: segments,
        shapes: shapes,
        annotations: annotations,
        symbols: symbols,
        lengthDisplay: lengthDisplay,
        areaDisplay: areaDisplay,
        scale: scale,
        clearScale: clearScale,
      ).normalized();

  DrawingDoc _raw({String? unit, List<DPoint>? points, List<DSegment>? segments, List<DShape>? shapes, List<DAnnotation>? annotations, List<DSymbol>? symbols, String? lengthDisplay, String? areaDisplay, DScale? scale, bool clearScale = false}) =>
      DrawingDoc(
        unit: unit ?? this.unit,
        points: points ?? this.points,
        segments: segments ?? this.segments,
        shapes: shapes ?? this.shapes,
        annotations: annotations ?? this.annotations,
        symbols: symbols ?? this.symbols,
        lengthDisplay: lengthDisplay ?? this.lengthDisplay,
        areaDisplay: areaDisplay ?? this.areaDisplay,
        scale: clearScale ? null : (scale ?? this.scale),
      );

  DPoint? point(String id) => points.where((p) => p.id == id).firstOrNull;
  DSegment? segment(String id) => segments.where((s) => s.id == id).firstOrNull;
  DShape? shape(String id) => shapes.where((s) => s.id == id).firstOrNull;
  DSymbol? symbol(String id) => symbols.where((s) => s.id == id).firstOrNull;
  DSegment? segmentBetween(String a, String b) => segments.where((s) => s.joins(a, b)).firstOrNull;

  double pixelLength(DSegment s) => (point(s.a)!.offset - point(s.b)!.offset).distance;

  /// Scale derived from a segment with a measured length.
  DScale? scaleFrom(String segmentId) {
    final s = segment(segmentId);
    if (s?.length == null || s!.length! <= 0 || point(s.a) == null || point(s.b) == null) return null;
    final px = pixelLength(s);
    return px > 0 ? DScale(segmentId, px / s.length!) : null;
  }

  /// Re-derives the scale from its reference segment; null if no longer valid.
  DrawingDoc normalized() {
    if (scale == null) return this;
    final s = scaleFrom(scale!.referenceSegmentId);
    return _raw(scale: s, clearScale: s == null);
  }

  List<Offset> shapeOffsets(DShape s) => s.pointIds.map((id) => point(id)?.offset).whereType<Offset>().toList();

  ShapeArea areaOf(DShape shape) {
    if (shape.manualArea != null) return ShapeArea(_round3(shape.manualArea!), AreaSource.manual);
    if (!shape.closed) return const ShapeArea(null, null);
    final pts = shape.pointIds.map((id) => point(id)!).toList();
    if (scale != null) {
      // A crossing outline has no meaningful shoelace area: refuse rather than mislead.
      if (polygonSelfIntersects(shapeOffsets(shape))) return const ShapeArea(null, null, selfIntersecting: true);
      return ShapeArea(_round3(polygonArea(pts) / math.pow(scale!.pixelsPerUnit, 2)), AreaSource.scale);
    }
    if (pts.length == 3) {
      final l = [for (var i = 0; i < 3; i++) segmentBetween(shape.pointIds[i], shape.pointIds[(i + 1) % 3])?.length];
      if (l.every((x) => x != null)) {
        final a = l[0]!, b = l[1]!, c = l[2]!;
        if (a + b > c && a + c > b && b + c > a) {
          final s = (a + b + c) / 2;
          return ShapeArea(_round3(math.sqrt(s * (s - a) * (s - b) * (s - c))), AreaSource.measuredEdges);
        }
      }
    }
    return const ShapeArea(null, null);
  }

  /// Sum of boundary shapes, or null unless every boundary area is known.
  double? get totalBoundaryArea {
    final b = shapes.where((s) => s.kind == ShapeKind.boundary).map(areaOf).toList();
    if (b.isEmpty || b.any((x) => x.area == null)) return null;
    return _round3(b.fold(0.0, (t, x) => t + x.area!));
  }

  Rect get bounds {
    final xs = [...points.map((p) => p.x), ...annotations.map((a) => a.x), ...symbols.map((s) => s.x)];
    final ys = [...points.map((p) => p.y), ...annotations.map((a) => a.y), ...symbols.map((s) => s.y)];
    if (xs.isEmpty) return const Rect.fromLTWH(0, 0, 100, 100);
    return Rect.fromLTRB(xs.reduce(math.min), ys.reduce(math.min), xs.reduce(math.max), ys.reduce(math.max));
  }

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'unit': unit,
        'points': points.map((p) => p.toJson()).toList(),
        'segments': segments.map((s) => s.toJson()).toList(),
        'shapes': shapes.map((s) => s.toJson()).toList(),
        'annotations': annotations.map((a) => a.toJson()).toList(),
        'symbols': symbols.map((s) => s.toJson()).toList(),
        if (lengthDisplay != null || areaDisplay != null) 'display': {'lengthUnit': ?lengthDisplay, 'areaUnit': ?areaDisplay},
        if (scale != null) 'scale': scale!.toJson(),
      };

  /// Loads schemaVersion 1 or 2 (v1 is migrated in memory: no symbols, default styles).
  static DrawingDoc fromJson(Map? j) {
    if (j == null || j.isEmpty) return const DrawingDoc();
    final sc = j['scale'] as Map?;
    final display = j['display'] as Map?;
    return DrawingDoc(
      unit: j['unit'] ?? 'FT',
      points: [for (final p in (j['points'] as List? ?? const [])) DPoint.fromJson(p)],
      segments: [for (final s in (j['segments'] as List? ?? const [])) DSegment.fromJson(s)],
      shapes: [for (final s in (j['shapes'] as List? ?? const [])) DShape.fromJson(s)],
      annotations: [for (final a in (j['annotations'] as List? ?? const [])) DAnnotation.fromJson(a)],
      symbols: [for (final s in (j['symbols'] as List? ?? const [])) DSymbol.fromJson(s)],
      lengthDisplay: display?['lengthUnit'],
      areaDisplay: display?['areaUnit'],
      scale: sc == null ? null : DScale(sc['referenceSegmentId'], (sc['pixelsPerUnit'] as num).toDouble()),
    );
  }
}

double polygonArea(List<DPoint> pts) {
  var s = 0.0;
  for (var i = 0; i < pts.length; i++) {
    final p = pts[i], q = pts[(i + 1) % pts.length];
    s += p.x * q.y - q.x * p.y;
  }
  return s.abs() / 2;
}

/// Proper crossing of segments ab and cd (shared endpoints and touching do not count).
bool segmentsCross(Offset a, Offset b, Offset c, Offset d) {
  double orient(Offset p, Offset q, Offset r) => (q.dx - p.dx) * (r.dy - p.dy) - (q.dy - p.dy) * (r.dx - p.dx);
  final o1 = orient(a, b, c), o2 = orient(a, b, d), o3 = orient(c, d, a), o4 = orient(c, d, b);
  const eps = 1e-9;
  return ((o1 > eps && o2 < -eps) || (o1 < -eps && o2 > eps)) && ((o3 > eps && o4 < -eps) || (o3 < -eps && o4 > eps));
}

/// True if any two non-adjacent edges of the outline cross.
bool polygonSelfIntersects(List<Offset> pts, {bool closed = true}) {
  final n = pts.length;
  final edges = closed ? n : n - 1;
  if (edges < 3) return false;
  for (var i = 0; i < edges; i++) {
    for (var j = i + 1; j < edges; j++) {
      if (j == i + 1 || (closed && i == 0 && j == edges - 1)) continue; // adjacent edges share a vertex
      if (segmentsCross(pts[i], pts[(i + 1) % n], pts[j], pts[(j + 1) % n])) return true;
    }
  }
  return false;
}
