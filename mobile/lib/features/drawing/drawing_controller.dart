import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'drawing_model.dart';

/// Editor tools. `line` is the classic polyline tool (closing a loop makes a boundary,
/// then rooms); `boundary` / `room` always produce that kind of closed shape.
enum EditorMode { select, point, line, boundary, room, texture, measure, symbol, annotate, eraser, pan }

enum SelectionType { point, segment, shape, annotation, symbol }

class Selection {
  const Selection(this.type, this.id);
  final SelectionType type;
  final String id;
}

enum SnapKind { vertex, midpoint, segment, alignment, grid }

class SnapSettings {
  bool enabled = true, vertex = true, midpoint = true, segment = true, alignment = true, grid = true;
  double gridSize = 20;
}

/// Where a pointer lands after snapping, plus what it snapped to (for guides).
class SnapResult {
  const SnapResult(this.position, {this.kind, this.pointId, this.segmentId, this.alignX, this.alignY});
  final Offset position;
  final SnapKind? kind;
  final String? pointId; // vertex snap: reuse this point
  final String? segmentId; // segment / midpoint snap: split this segment here
  final Offset? alignX, alignY; // the points the position is aligned with (vertical / horizontal guide)
}

/// Editing operations with snapshot-based undo/redo (documents are immutable
/// and small, so each step stores the whole previous document).
class DrawingController extends ChangeNotifier {
  DrawingController(DrawingDoc initial) : _doc = initial;

  static const _uuid = Uuid();
  static const snapRadius = 22.0; // vertex snap, in screen pixels
  static const _fineSnap = 8.0; // segment / midpoint / alignment / grid, in screen pixels
  static const _maxHistory = 100;

  DrawingDoc _doc;
  final List<DrawingDoc> _undo = [], _redo = [];
  EditorMode mode = EditorMode.line;
  Selection? selection;
  String? chainLast; // last point of the polyline being drawn
  final List<String> chain = [];
  bool dirty = false;
  final snap = SnapSettings();

  /// Screen pixels per scene unit (set by the editor) so snap distances feel constant.
  double viewScale = 1;

  /// Live preview of the next point while the finger is down (drag-to-preview).
  SnapResult? preview;

  /// Selected style for the Texture tool and selected symbol type for the Symbols tool.
  String material = 'residential';
  String symbolType = 'door';

  /// Shape being reopened: closing the chain updates it instead of creating a new one.
  String? _reopenId;

  /// One-shot message for the UI (warnings such as self-intersection).
  String? message;

  DrawingDoc get doc => _doc;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  bool get drawingMode => const [EditorMode.line, EditorMode.boundary, EditorMode.room, EditorMode.point].contains(mode);

  String _id(String prefix) => '$prefix${_uuid.v4().substring(0, 8)}';

  String? takeMessage() {
    final m = message;
    message = null;
    return m;
  }

  void _commit(DrawingDoc next) {
    _undo.add(_doc);
    if (_undo.length > _maxHistory) _undo.removeAt(0);
    _redo.clear();
    _doc = next.normalized();
    dirty = true;
    notifyListeners();
  }

  void undo() {
    if (!canUndo) return;
    _redo.add(_doc);
    _doc = _undo.removeLast();
    _clearTransient();
  }

  void redo() {
    if (!canRedo) return;
    _undo.add(_doc);
    _doc = _redo.removeLast();
    _clearTransient();
  }

  void _clearTransient() {
    selection = null;
    chain.clear();
    chainLast = null;
    preview = null;
    _reopenId = null;
    dirty = true;
    notifyListeners();
  }

  void setMode(EditorMode m) {
    mode = m;
    finishChain();
    selection = null;
    preview = null;
    notifyListeners();
  }

  void setUnit(String unit) {
    if (unit == _doc.unit) return;
    // Measured values are not converted silently: changing unit clears scale only.
    _commit(_doc.copyWith(unit: unit, clearScale: true));
  }

  void setDisplay({String? length, String? area}) => _commit(_doc.copyWith(lengthDisplay: length, areaDisplay: area));

  // ───────── hit testing (radii in screen pixels) ─────────
  double _r(double px) => px / viewScale;

  DPoint? hitPoint(double x, double y, {double radius = snapRadius, Set<String> exclude = const {}}) {
    DPoint? best;
    var bestD = _r(radius);
    for (final p in _doc.points) {
      if (exclude.contains(p.id)) continue;
      final d = (p.offset - Offset(x, y)).distance;
      if (d <= bestD) {
        best = p;
        bestD = d;
      }
    }
    return best;
  }

  DSegment? hitSegment(double x, double y, {double tolerance = 14}) {
    DSegment? best;
    var bestD = _r(tolerance);
    for (final s in _doc.segments) {
      final a = _doc.point(s.a)?.offset, b = _doc.point(s.b)?.offset;
      if (a == null || b == null) continue;
      final d = distToSegment(Offset(x, y), a, b);
      if (d <= bestD) {
        best = s;
        bestD = d;
      }
    }
    return best;
  }

  DAnnotation? hitAnnotation(double x, double y) => _doc.annotations.where((a) => (Offset(a.x, a.y) - Offset(x, y)).distance <= _r(30)).firstOrNull;

  DSymbol? hitSymbol(double x, double y) {
    for (final s in _doc.symbols.reversed) {
      if ((s.offset - Offset(x, y)).distance <= s.size / 2 + _r(10)) return s;
    }
    return null;
  }

  DShape? hitShape(double x, double y) {
    for (final s in _doc.shapes.reversed) {
      if (pointInPolygon(Offset(x, y), _doc.shapeOffsets(s))) return s;
    }
    return null;
  }

  /// Label anchor of a segment (midpoint + engineer offset) for label dragging.
  Offset segmentLabelAt(DSegment s) {
    final a = _doc.point(s.a)!.offset, b = _doc.point(s.b)!.offset;
    return (a + b) / 2 + (s.labelOffset ?? Offset.zero);
  }

  Offset shapeLabelAt(DShape s) {
    final pts = _doc.shapeOffsets(s);
    return pts.fold(Offset.zero, (t, p) => t + p) / pts.length.toDouble() + (s.labelOffset ?? Offset.zero);
  }

  // ───────── snapping ─────────
  /// Snaps a raw scene position. Priority: vertex › midpoint › segment › alignment › grid.
  SnapResult snapAt(Offset raw, {Set<String> exclude = const {}}) {
    if (!snap.enabled) return SnapResult(raw);
    if (snap.vertex) {
      final p = hitPoint(raw.dx, raw.dy, exclude: exclude);
      if (p != null) return SnapResult(p.offset, kind: SnapKind.vertex, pointId: p.id);
    }
    final fine = _r(_fineSnap);
    if (snap.midpoint || snap.segment) {
      for (final s in _doc.segments) {
        if (exclude.contains(s.a) || exclude.contains(s.b)) continue;
        final a = _doc.point(s.a)?.offset, b = _doc.point(s.b)?.offset;
        if (a == null || b == null) continue;
        final mid = (a + b) / 2;
        if (snap.midpoint && (mid - raw).distance <= fine) return SnapResult(mid, kind: SnapKind.midpoint, segmentId: s.id);
        if (snap.segment) {
          final proj = projectOnSegment(raw, a, b);
          if (proj != null && (proj - raw).distance <= fine) return SnapResult(proj, kind: SnapKind.segment, segmentId: s.id);
        }
      }
    }
    var pos = raw;
    Offset? ax, ay;
    if (snap.alignment) {
      double bestX = fine, bestY = fine;
      for (final p in _doc.points) {
        if (exclude.contains(p.id)) continue;
        final dx = (p.x - raw.dx).abs(), dy = (p.y - raw.dy).abs();
        if (dx < bestX) {
          bestX = dx;
          ax = p.offset;
        }
        if (dy < bestY) {
          bestY = dy;
          ay = p.offset;
        }
      }
      pos = Offset(ax?.dx ?? pos.dx, ay?.dy ?? pos.dy);
      if (ax != null || ay != null) return SnapResult(pos, kind: SnapKind.alignment, alignX: ax, alignY: ay);
    }
    if (snap.grid) {
      final g = snap.gridSize;
      final gp = Offset((raw.dx / g).roundToDouble() * g, (raw.dy / g).roundToDouble() * g);
      if ((gp - raw).distance <= fine) return SnapResult(gp, kind: SnapKind.grid);
    }
    return SnapResult(raw);
  }

  // ───────── drawing with live preview ─────────
  /// Finger down / moving in a drawing tool: show where the point would go.
  void previewAt(double x, double y) {
    preview = snapAt(Offset(x, y));
    notifyListeners();
  }

  /// Finger released: place the previewed point.
  String? confirmPreview() {
    final p = preview;
    preview = null;
    if (p == null) return null;
    return _place(p);
  }

  void cancelPreview() {
    preview = null;
    notifyListeners();
  }

  /// Whether the previewed next segment would cross the chain drawn so far.
  bool get previewCrosses {
    if (preview == null || chainLast == null || chain.length < 2) return false;
    final a = _doc.point(chainLast!)!.offset, b = preview!.position;
    final pts = chain.map((id) => _doc.point(id)!.offset).toList();
    for (var i = 0; i < pts.length - 2; i++) {
      if (segmentsCross(a, b, pts[i], pts[i + 1])) return true;
    }
    return false;
  }

  // ───────── tap handling ─────────
  /// Returns a shape id when a tap closes a polygon (caller may ask for kind/label).
  String? tap(double x, double y) {
    switch (mode) {
      case EditorMode.line:
      case EditorMode.boundary:
      case EditorMode.room:
      case EditorMode.point:
        return _place(snapAt(Offset(x, y)));
      case EditorMode.select:
      case EditorMode.measure:
        _select(x, y);
      case EditorMode.texture:
        final sh = hitShape(x, y);
        if (sh != null) applyMaterial(sh.id, material);
      case EditorMode.symbol:
        addSymbol(x, y, symbolType);
      case EditorMode.eraser:
        _select(x, y);
        deleteSelection();
      case EditorMode.annotate:
      case EditorMode.pan:
        break;
    }
    return null;
  }

  void _select(double x, double y) {
    final p = hitPoint(x, y);
    final sy = p == null ? hitSymbol(x, y) : null;
    final a = p == null && sy == null ? hitAnnotation(x, y) : null;
    final s = p == null && sy == null && a == null ? hitSegment(x, y) : null;
    final sh = p == null && sy == null && a == null && s == null ? hitShape(x, y) : null;
    selection = p != null
        ? Selection(SelectionType.point, p.id)
        : sy != null
            ? Selection(SelectionType.symbol, sy.id)
            : a != null
                ? Selection(SelectionType.annotation, a.id)
                : s != null
                    ? Selection(SelectionType.segment, s.id)
                    : sh != null
                        ? Selection(SelectionType.shape, sh.id)
                        : null;
    // The Measure tool works on walls (lengths) and shapes (area labels) only.
    if (mode == EditorMode.measure) {
      final seg = s ?? hitSegment(x, y);
      final shape = seg == null ? hitShape(x, y) : null;
      selection = seg != null ? Selection(SelectionType.segment, seg.id) : shape != null ? Selection(SelectionType.shape, shape.id) : null;
    }
    notifyListeners();
  }

  String? _place(SnapResult at) {
    // Tapping the chain's first point closes the polygon.
    if (mode != EditorMode.point && at.pointId != null && canClose && at.pointId == chain.first) return closeChain();
    var next = _doc;
    var pointId = at.pointId;
    if (pointId == null) {
      pointId = _id('p');
      next = next.copyWith(points: [...next.points, DPoint(pointId, at.position.dx, at.position.dy)]);
      if (at.segmentId != null) next = _split(next, at.segmentId!, pointId);
    }
    if (mode == EditorMode.point) {
      if (!identical(next, _doc)) _commit(next);
      selection = Selection(SelectionType.point, pointId);
      notifyListeners();
      return null;
    }
    if (chainLast != null && chainLast != pointId && next.segmentBetween(chainLast!, pointId) == null) {
      next = next.copyWith(segments: [...next.segments, DSegment(_id('s'), chainLast!, pointId)]);
    }
    if (!identical(next, _doc)) _commit(next);
    if (chain.isEmpty || chain.last != pointId) chain.add(pointId);
    chainLast = pointId;
    notifyListeners();
    return null;
  }

  /// Splits segment [segId] at the new point [pointId] (a real junction). Measured
  /// lengths cannot be divided without new measurements, so both halves are unmeasured.
  DrawingDoc _split(DrawingDoc d, String segId, String pointId) {
    final s = d.segment(segId);
    if (s == null) return d;
    final first = DSegment(s.id, s.a, pointId, label: s.label, style: s.style);
    final second = DSegment(_id('s'), pointId, s.b, style: s.style);
    if (s.length != null) message = 'Wall split at a junction: re-enter the measured lengths of both parts.';
    final shapes = [
      for (final sh in d.shapes)
        () {
          final ids = sh.pointIds;
          for (var i = 0; i < ids.length; i++) {
            final j = (i + 1) % ids.length;
            if (!sh.closed && j == 0) break;
            if ((ids[i] == s.a && ids[j] == s.b) || (ids[i] == s.b && ids[j] == s.a)) {
              return sh.copyWith(pointIds: [...ids.sublist(0, i + 1), pointId, ...ids.sublist(i + 1)]);
            }
          }
          return sh;
        }(),
    ];
    return d.copyWith(segments: [for (final x in d.segments) x.id == segId ? first : x, second], shapes: shapes);
  }

  /// True while drawing a chain of at least three points (a closable shape).
  bool get canClose => chain.length >= 3;

  /// Joins the last point of the current chain back to its first point and
  /// records the closed shape. Returns the shape id, or null if the chain is too short.
  String? closeChain() {
    if (!canClose || chainLast == null) return null;
    final first = chain.first;
    var next = _doc;
    if (next.segmentBetween(chainLast!, first) == null) {
      next = next.copyWith(segments: [...next.segments, DSegment(_id('s'), chainLast!, first)]);
    }
    final ids = List.of(chain);
    final String shapeId;
    if (_reopenId != null && next.shape(_reopenId!) != null) {
      shapeId = _reopenId!;
      next = next.copyWith(shapes: [for (final s in next.shapes) s.id == shapeId ? s.copyWith(pointIds: ids, closed: true) : s]);
    } else {
      shapeId = _id('sh');
      final kind = switch (mode) {
        EditorMode.boundary => ShapeKind.boundary,
        EditorMode.room => ShapeKind.room,
        _ => _doc.shapes.any((s) => s.kind == ShapeKind.boundary) ? ShapeKind.room : ShapeKind.boundary,
      };
      next = next.copyWith(shapes: [...next.shapes, DShape(shapeId, kind, ids)]);
    }
    if (polygonSelfIntersects(next.shapeOffsets(next.shape(shapeId)!))) {
      message = 'This outline crosses itself. Move points so the walls do not cross — its area cannot be calculated.';
    }
    _commit(next);
    _reopenId = null;
    finishChain();
    selection = Selection(SelectionType.shape, shapeId);
    notifyListeners();
    return shapeId;
  }

  void finishChain() {
    // An open chain being reopened is saved back as an open shape.
    if (_reopenId != null && chain.length >= 3) {
      final ids = List.of(chain);
      final id = _reopenId!;
      _reopenId = null;
      _commit(_doc.copyWith(shapes: [for (final s in _doc.shapes) s.id == id ? s.copyWith(pointIds: ids, closed: false) : s]));
    }
    _reopenId = null;
    chain.clear();
    chainLast = null;
    preview = null;
    notifyListeners();
  }

  /// Continue drawing from an existing point (it becomes the start of a new chain).
  void continueFrom(String pointId) {
    mode = EditorMode.line;
    selection = null;
    chain
      ..clear()
      ..add(pointId);
    chainLast = pointId;
    notifyListeners();
  }

  /// Reopens a closed shape: removes its closing wall and continues drawing from its last point.
  void reopenShape(String shapeId) {
    final s = _doc.shape(shapeId);
    if (s == null || !s.closed) return;
    final closing = _doc.segmentBetween(s.pointIds.last, s.pointIds.first);
    final usedElsewhere = closing != null && _doc.shapes.any((o) => o.id != s.id && _edgeIn(o, closing.a, closing.b));
    _commit(_doc.copyWith(
      shapes: [for (final x in _doc.shapes) x.id == shapeId ? x.copyWith(closed: false) : x],
      segments: closing == null || usedElsewhere ? null : _doc.segments.where((x) => x.id != closing.id).toList(),
    ));
    mode = EditorMode.line;
    selection = null;
    _reopenId = shapeId;
    chain
      ..clear()
      ..addAll(s.pointIds);
    chainLast = s.pointIds.last;
    notifyListeners();
  }

  bool _edgeIn(DShape s, String a, String b) {
    final ids = s.pointIds;
    for (var i = 0; i < ids.length; i++) {
      final j = (i + 1) % ids.length;
      if (!s.closed && j == 0) break;
      if ((ids[i] == a && ids[j] == b) || (ids[i] == b && ids[j] == a)) return true;
    }
    return false;
  }

  // ───────── dragging ─────────
  DrawingDoc? _dragStart;
  Offset? _dragOrigin;
  String? _dragLabel; // 'seg:<id>' or 'shape:<id>' when dragging a label

  void startDrag(double x, double y) {
    if (mode != EditorMode.select && mode != EditorMode.measure) return;
    final here = Offset(x, y);
    // Labels of the current selection can be dragged to a clearer spot.
    final sel = selection;
    if (sel?.type == SelectionType.segment) {
      final s = _doc.segment(sel!.id);
      if (s != null && (segmentLabelAt(s) - here).distance <= _r(28)) _dragLabel = 'seg:${s.id}';
    } else if (sel?.type == SelectionType.shape && mode == EditorMode.measure) {
      // Area labels move with the Measure tool; in Select a drag moves the whole shape.
      final s = _doc.shape(sel!.id);
      if (s != null && (shapeLabelAt(s) - here).distance <= _r(28)) _dragLabel = 'shape:${s.id}';
    }
    if (_dragLabel == null && mode == EditorMode.select) {
      final p = hitPoint(x, y);
      final sy = p == null ? hitSymbol(x, y) : null;
      final a = p == null && sy == null ? hitAnnotation(x, y) : null;
      if (p != null) selection = Selection(SelectionType.point, p.id);
      if (sy != null) selection = Selection(SelectionType.symbol, sy.id);
      if (a != null) selection = Selection(SelectionType.annotation, a.id);
      // Dragging inside the selected shape moves the whole shape.
      final movingShape = p == null && sy == null && a == null && sel?.type == SelectionType.shape && hitShape(x, y)?.id == sel!.id;
      if (p == null && sy == null && a == null && !movingShape) {
        notifyListeners();
        return;
      }
    } else if (_dragLabel == null) {
      return;
    }
    _dragStart = _doc;
    _dragOrigin = here;
    notifyListeners();
  }

  void dragTo(double x, double y) {
    final start = _dragStart, origin = _dragOrigin, sel = selection;
    if (start == null || origin == null || sel == null) return;
    final delta = Offset(x, y) - origin;
    if (_dragLabel != null) {
      final id = _dragLabel!.split(':')[1];
      if (_dragLabel!.startsWith('seg:')) {
        final s = start.segment(id)!;
        _doc = _doc.copyWith(segments: [for (final x in _doc.segments) x.id == id ? x.copyWith(labelOffset: (s.labelOffset ?? Offset.zero) + delta) : x]);
      } else {
        final s = start.shape(id)!;
        _doc = _doc.copyWith(shapes: [for (final x in _doc.shapes) x.id == id ? x.copyWith(labelOffset: (s.labelOffset ?? Offset.zero) + delta) : x]);
      }
    } else {
      switch (sel.type) {
        case SelectionType.point:
          final snapped = snapAt(Offset(x, y), exclude: {sel.id});
          // Never merge into another vertex while dragging; just align/grid.
          final pos = snapped.kind == SnapKind.vertex ? Offset(x, y) : snapped.position;
          _doc = _doc.copyWith(points: [for (final p in _doc.points) p.id == sel.id ? p.moved(pos.dx, pos.dy) : p]);
          preview = snapped.kind == SnapKind.alignment || snapped.kind == SnapKind.grid ? snapped : null;
        case SelectionType.annotation:
          final a = start.annotations.firstWhere((a) => a.id == sel.id);
          _doc = _doc.copyWith(annotations: [for (final x in _doc.annotations) x.id == sel.id ? x.copyWith(x: a.x + delta.dx, y: a.y + delta.dy) : x]);
        case SelectionType.symbol:
          final s = start.symbol(sel.id)!;
          _doc = _doc.copyWith(symbols: [for (final x in _doc.symbols) x.id == sel.id ? x.copyWith(x: s.x + delta.dx, y: s.y + delta.dy) : x]);
        case SelectionType.shape:
          final ids = start.shape(sel.id)!.pointIds.toSet();
          _doc = _doc.copyWith(points: [for (final p in start.points) ids.contains(p.id) ? p.moved(p.x + delta.dx, p.y + delta.dy) : p]);
        case SelectionType.segment:
          break;
      }
    }
    notifyListeners();
  }

  void endDrag() {
    if (_dragStart == null) return;
    _undo.add(_dragStart!);
    _redo.clear();
    _dragStart = null;
    _dragOrigin = null;
    _dragLabel = null;
    preview = null;
    _doc = _doc.normalized();
    dirty = true;
    notifyListeners();
  }

  bool get dragging => _dragStart != null;

  // ───────── edits on selection ─────────
  void addAnnotation(double x, double y, String text) => _commit(_doc.copyWith(annotations: [..._doc.annotations, DAnnotation(_id('n'), x, y, text)]));

  void updateAnnotation(String id, String text) =>
      _commit(_doc.copyWith(annotations: [for (final a in _doc.annotations) a.id == id ? a.copyWith(text: text) : a]));

  void updateSegment(String id, {double? length, bool clearLength = false, String? label, String? style, bool clearStyle = false, bool resetLabel = false}) => _commit(_doc.copyWith(segments: [
        for (final s in _doc.segments)
          if (s.id != id)
            s
          else
            () {
              final u = s.copyWith(length: length, clearLength: clearLength, label: label, style: style, clearStyle: clearStyle);
              return resetLabel ? DSegment(u.id, u.a, u.b, length: u.length, label: u.label, style: u.style) : u;
            }(),
      ]));

  void updateShape(String id, {ShapeKind? kind, String? label, double? manualArea, bool clearManualArea = false}) =>
      _commit(_doc.copyWith(shapes: [for (final s in _doc.shapes) s.id == id ? s.copyWith(kind: kind, label: label, manualArea: manualArea, clearManualArea: clearManualArea) : s]));

  /// Applies a catalogue material (fill, pattern, border, line style) to a closed shape.
  bool applyMaterial(String shapeId, String materialId, {double? opacity}) {
    final s = _doc.shape(shapeId);
    if (s == null) return false;
    if (!s.closed) {
      message = 'Textures fill closed shapes only. Close the outline first.';
      notifyListeners();
      return false;
    }
    _commit(_doc.copyWith(shapes: [for (final x in _doc.shapes) x.id == shapeId ? x.copyWith(clearStyle: true, material: materialId, fillOpacity: opacity) : x]));
    return true;
  }

  void clearMaterial(String shapeId) => _commit(_doc.copyWith(shapes: [for (final x in _doc.shapes) x.id == shapeId ? x.copyWith(clearStyle: true) : x]));

  void addSymbol(double x, double y, String type) {
    final id = _id('y');
    _commit(_doc.copyWith(symbols: [..._doc.symbols, DSymbol(id, type, x, y, size: 30 / viewScale.clamp(0.5, 2))]));
    selection = Selection(SelectionType.symbol, id);
    notifyListeners();
  }

  void updateSymbol(String id, {double? rotation, double? size, String? label}) => _commit(_doc.copyWith(symbols: [
        for (final s in _doc.symbols) s.id == id ? s.copyWith(rotation: rotation == null ? null : ((rotation % 360) + 360) % 360, size: size?.clamp(4, 2000), label: label) : s,
      ]));

  /// Inserts a new point in the middle of a segment (splitting it).
  String? insertPointOn(String segmentId) {
    final s = _doc.segment(segmentId);
    if (s == null) return null;
    final mid = (_doc.point(s.a)!.offset + _doc.point(s.b)!.offset) / 2;
    final id = _id('p');
    var next = _doc.copyWith(points: [..._doc.points, DPoint(id, mid.dx, mid.dy)]);
    next = _split(next, segmentId, id);
    _commit(next);
    selection = Selection(SelectionType.point, id);
    notifyListeners();
    return id;
  }

  /// Copies a shape (with its walls and style) next to the original.
  String? duplicateShape(String shapeId, {Offset offset = const Offset(30, 30)}) {
    final s = _doc.shape(shapeId);
    if (s == null) return null;
    final map = {for (final p in s.pointIds) p: _id('p')};
    final pts = [for (final p in s.pointIds) _doc.point(p)!].map((p) => DPoint(map[p.id]!, p.x + offset.dx, p.y + offset.dy)).toList();
    final segs = <DSegment>[];
    for (var i = 0; i < s.pointIds.length; i++) {
      final j = (i + 1) % s.pointIds.length;
      if (!s.closed && j == 0) break;
      final orig = _doc.segmentBetween(s.pointIds[i], s.pointIds[j]);
      segs.add(DSegment(_id('s'), map[s.pointIds[i]]!, map[s.pointIds[j]]!, length: orig?.length, label: orig?.label, style: orig?.style));
    }
    final copyId = _id('sh');
    final copy = DShape(copyId, s.kind, [for (final p in s.pointIds) map[p]!],
        closed: s.closed, label: s.label == null ? null : '${s.label} (copy)', material: s.material, fillColor: s.fillColor, fillOpacity: s.fillOpacity, pattern: s.pattern, borderColor: s.borderColor, borderWidth: s.borderWidth, lineStyle: s.lineStyle);
    _commit(_doc.copyWith(points: [..._doc.points, ...pts], segments: [..._doc.segments, ...segs], shapes: [..._doc.shapes, copy]));
    selection = Selection(SelectionType.shape, copyId);
    notifyListeners();
    return copyId;
  }

  String? duplicateSymbol(String id) {
    final s = _doc.symbol(id);
    if (s == null) return null;
    final nid = _id('y');
    _commit(_doc.copyWith(symbols: [..._doc.symbols, DSymbol(nid, s.type, s.x + 20, s.y + 20, rotation: s.rotation, size: s.size, label: s.label)]));
    selection = Selection(SelectionType.symbol, nid);
    notifyListeners();
    return nid;
  }

  /// Uses a segment with a measured length as the drawing scale.
  bool setScaleFrom(String segmentId) {
    final sc = _doc.scaleFrom(segmentId);
    if (sc == null) return false;
    _commit(_doc.copyWith(scale: sc));
    return true;
  }

  void clearScale() => _commit(_doc.copyWith(clearScale: true));

  void deleteSelection() {
    final sel = selection;
    if (sel == null) return;
    var d = _doc;
    switch (sel.type) {
      case SelectionType.point:
        // Remove the point; neighbours in each shape are joined so outlines stay connected.
        final extraSegs = <DSegment>[];
        final shapes = <DShape>[];
        for (final s in d.shapes) {
          final i = s.pointIds.indexOf(sel.id);
          if (i < 0) {
            shapes.add(s);
            continue;
          }
          final ids = [...s.pointIds]..removeAt(i);
          if (ids.length < 3) continue;
          final prev = s.pointIds[(i - 1 + s.pointIds.length) % s.pointIds.length], nxt = s.pointIds[(i + 1) % s.pointIds.length];
          final interior = s.closed || (i > 0 && i < s.pointIds.length - 1);
          if (interior && d.segmentBetween(prev, nxt) == null && !extraSegs.any((x) => x.joins(prev, nxt))) extraSegs.add(DSegment(_id('s'), prev, nxt));
          shapes.add(s.copyWith(pointIds: ids));
        }
        d = d.copyWith(
          points: d.points.where((p) => p.id != sel.id).toList(),
          segments: [...d.segments.where((s) => s.a != sel.id && s.b != sel.id), ...extraSegs],
          shapes: shapes,
        );
      case SelectionType.segment:
        d = d.copyWith(segments: d.segments.where((s) => s.id != sel.id).toList());
      case SelectionType.shape:
        d = d.copyWith(shapes: d.shapes.where((s) => s.id != sel.id).toList());
      case SelectionType.annotation:
        d = d.copyWith(annotations: d.annotations.where((a) => a.id != sel.id).toList());
      case SelectionType.symbol:
        d = d.copyWith(symbols: d.symbols.where((s) => s.id != sel.id).toList());
    }
    selection = null;
    _commit(d);
  }

  void markSaved() {
    dirty = false;
    notifyListeners();
  }
}

double distToSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return (p - a).distance;
  var t = ((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / len2;
  t = t.clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

/// Foot of the perpendicular from p onto ab, if it falls strictly inside the segment.
Offset? projectOnSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return null;
  final t = ((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / len2;
  if (t <= 0.02 || t >= 0.98) return null;
  return a + ab * t;
}

bool pointInPolygon(Offset p, List<Offset> poly) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    if ((poly[i].dy > p.dy) != (poly[j].dy > p.dy) && p.dx < (poly[j].dx - poly[i].dx) * (p.dy - poly[i].dy) / (poly[j].dy - poly[i].dy) + poly[i].dx) {
      inside = !inside;
    }
  }
  return inside;
}
