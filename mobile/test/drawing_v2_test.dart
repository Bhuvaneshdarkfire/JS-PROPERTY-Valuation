import 'package:dpb_field/core/catalog.dart';
import 'package:dpb_field/features/drawing/drawing_controller.dart';
import 'package:dpb_field/features/drawing/drawing_model.dart';
import 'package:dpb_field/features/drawing/drawing_painter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/catalog.dart';

DrawingDoc square({bool measured = true}) => DrawingDoc.fromJson({
      'schemaVersion': 1,
      'unit': 'FT',
      'points': [
        {'id': 'p1', 'x': 0, 'y': 0}, {'id': 'p2', 'x': 100, 'y': 0}, {'id': 'p3', 'x': 100, 'y': 100}, {'id': 'p4', 'x': 0, 'y': 100},
      ],
      'segments': [
        {'id': 's1', 'a': 'p1', 'b': 'p2', if (measured) 'length': 40}, {'id': 's2', 'a': 'p2', 'b': 'p3'}, {'id': 's3', 'a': 'p3', 'b': 'p4'}, {'id': 's4', 'a': 'p4', 'b': 'p1'},
      ],
      'shapes': [
        {'id': 'b', 'kind': 'boundary', 'pointIds': ['p1', 'p2', 'p3', 'p4'], 'closed': true},
      ],
      'annotations': [],
    });

void main() {
  setUpAll(loadTestCatalog);

  group('format v2', () {
    test('v1 documents load and save as v2 without losing anything', () {
      final d = square();
      final j = d.toJson();
      expect(j['schemaVersion'], 2);
      expect(j['symbols'], isEmpty);
      expect(j['points'], hasLength(4));
      expect(DrawingDoc.fromJson(j).toJson(), j);
    });

    test('round-trips styles, symbols, label offsets and display units', () {
      final d = square().copyWith(
        shapes: [square().shapes.first.copyWith(material: 'brick', fillOpacity: 0.4, labelOffset: const Offset(5, -5))],
        segments: [for (final s in square().segments) s.id == 's1' ? s.copyWith(style: 'fence', labelOffset: const Offset(0, 12)) : s],
        symbols: [const DSymbol('y1', 'north_arrow', 120, -10, rotation: 15, size: 30, label: 'N')],
        lengthDisplay: 'FT_IN',
        areaDisplay: 'CENT',
      );
      final j = d.toJson();
      expect(j['display'], {'lengthUnit': 'FT_IN', 'areaUnit': 'CENT'});
      expect((j['shapes'] as List).first, containsPair('material', 'brick'));
      expect(DrawingDoc.fromJson(j).toJson(), j);
    });

    test('unit display matches the server formatter', () {
      expect(formatLength(12.5, 'FT', 'FT_IN'), "12' 6\"");
      expect(formatLength(12.99, 'FT', 'FT_IN'), "13' 0\"");
      expect(formatLength(10, 'FT', 'IN'), '120 in');
      expect(formatLength(10, 'FT', 'M'), '3.05 m');
      expect(formatLength(3, 'M', 'FT'), '9.84 ft');
      expect(formatArea(435.6, 'SQFT', 'CENT'), '1 cents');
      expect(formatArea(43560, 'SQFT', 'ACRE'), '1 acres');
      expect(formatArea(100, 'SQM', 'SQFT'), '1076.39 sq ft');
    });

    test('parses feet-inch entries', () {
      expect(parseLength('12.5', 'FT'), 12.5);
      expect(parseLength("12' 6\"", 'FT'), 12.5);
      expect(parseLength('12 ft 6 in', 'FT'), 12.5);
      expect(parseLength('150in', 'FT'), 12.5);
      expect(parseLength('3 m', 'M'), 3);
      expect(parseLength('abc', 'FT'), isNull);
    });

    test('self-intersecting outlines have no scale area', () {
      final d = DrawingDoc.fromJson({
        'unit': 'FT',
        'points': [{'id': 'a', 'x': 0, 'y': 0}, {'id': 'b', 'x': 100, 'y': 0}, {'id': 'c', 'x': 0, 'y': 50}, {'id': 'd', 'x': 100, 'y': 50}],
        'segments': [{'id': 's', 'a': 'a', 'b': 'b', 'length': 40}],
        'shapes': [{'id': 'x', 'kind': 'boundary', 'pointIds': ['a', 'b', 'c', 'd'], 'closed': true}],
      });
      final scaled = d.copyWith(scale: d.scaleFrom('s'));
      final a = scaled.areaOf(scaled.shapes.first);
      expect(a.area, isNull);
      expect(a.selfIntersecting, isTrue);
      expect(polygonSelfIntersects(scaled.shapeOffsets(scaled.shapes.first)), isTrue);
      final ok = square().copyWith(scale: square().scaleFrom('s1'));
      expect(ok.totalBoundaryArea, 1600);
    });
  });

  group('snapping', () {
    test('vertex beats everything; disabled snapping returns the raw point', () {
      final c = DrawingController(square());
      expect(c.snapAt(const Offset(5, 4)).pointId, 'p1');
      c.snap.enabled = false;
      expect(c.snapAt(const Offset(5, 4)).position, const Offset(5, 4));
    });

    test('midpoint, wall, alignment and grid', () {
      final c = DrawingController(square());
      final mid = c.snapAt(const Offset(52, 3));
      expect(mid.kind, SnapKind.midpoint);
      expect(mid.position, const Offset(50, 0));
      final wall = c.snapAt(const Offset(30, 5));
      expect(wall.kind, SnapKind.segment);
      expect(wall.position, const Offset(30, 0));
      final align = c.snapAt(const Offset(203, 96));
      expect(align.kind, SnapKind.alignment);
      expect(align.position.dy, 100);
      c.snap.alignment = false;
      final grid = c.snapAt(const Offset(243, 263));
      expect(grid.kind, SnapKind.grid);
      expect(grid.position, const Offset(240, 260));
    });

    test('snap distances are in screen pixels (zoom aware)', () {
      final c = DrawingController(square())..viewScale = 4;
      expect(c.snapAt(const Offset(10, 10)).pointId, isNull); // 14 scene units = 56 px away
      expect(c.snapAt(const Offset(3, 3)).pointId, 'p1');
    });

    test('placing a point on a wall splits it at a real junction', () {
      final c = DrawingController(square())..setMode(EditorMode.point);
      c.tap(30, 4);
      expect(c.doc.points, hasLength(5));
      expect(c.doc.segments, hasLength(5));
      expect(c.doc.segment('s1')!.length, isNull); // measured length cannot be divided
      expect(c.takeMessage(), contains('re-enter the measured lengths'));
      expect(c.doc.shapes.single.pointIds, hasLength(5));
      expect(c.doc.shapes.single.pointIds[1], isNot('p2'));
    });
  });

  group('drawing tools', () {
    test('drag to preview, release to confirm with a dashed preview segment', () {
      final c = DrawingController(const DrawingDoc())..setMode(EditorMode.boundary);
      c.previewAt(0, 0);
      c.confirmPreview();
      c.previewAt(57, 3);
      expect(c.preview, isNotNull);
      expect(c.doc.points, hasLength(1)); // nothing placed while previewing
      c.previewAt(100, 1);
      c.confirmPreview();
      expect(c.doc.points.last.y, 0); // aligned with the first point
      expect(c.doc.segments, hasLength(1));
      c.tap(100, 100);
      c.tap(0, 100);
      final id = c.tap(1, 1);
      expect(c.doc.shape(id!)!.kind, ShapeKind.boundary);
    });

    test('room tool always makes rooms; crossing outlines warn', () {
      final c = DrawingController(const DrawingDoc())..setMode(EditorMode.room);
      for (final p in const [Offset(0, 0), Offset(100, 0), Offset(0, 100), Offset(100, 100)]) {
        c.tap(p.dx, p.dy);
      }
      c.previewAt(1, 1);
      final id = c.confirmPreview();
      expect(c.doc.shape(id!)!.kind, ShapeKind.room);
      expect(c.takeMessage(), contains('crosses itself'));
    });

    test('preview reports a crossing before it is placed', () {
      final c = DrawingController(const DrawingDoc())..setMode(EditorMode.line);
      c.snap.enabled = false;
      for (final p in const [Offset(0, 0), Offset(100, 0), Offset(100, 100)]) {
        c.tap(p.dx, p.dy);
      }
      c.previewAt(50, -50);
      expect(c.previewCrosses, isTrue);
      c.previewAt(0, 100);
      expect(c.previewCrosses, isFalse);
    });

    test('insert, duplicate, reopen and re-close a shape', () {
      final c = DrawingController(square())..setMode(EditorMode.select);
      final pid = c.insertPointOn('s3')!;
      expect(c.doc.shapes.single.pointIds, contains(pid));
      final copy = c.duplicateShape('b')!;
      expect(c.doc.shapes, hasLength(2));
      expect(c.doc.shape(copy)!.pointIds, hasLength(5));
      expect(c.doc.segments.where((s) => s.length == 40), hasLength(2)); // measured wall copied
      final segCount = c.doc.segments.length;
      c.reopenShape('b');
      expect(c.doc.shape('b')!.closed, isFalse);
      expect(c.doc.segments, hasLength(segCount - 1));
      expect(c.mode, EditorMode.line);
      expect(c.closeChain(), 'b');
      expect(c.doc.shape('b')!.closed, isTrue);
      expect(c.doc.shapes, hasLength(2));
    });

    test('continue drawing from an existing point', () {
      final c = DrawingController(square());
      c.continueFrom('p3');
      c.snap.enabled = false;
      c.tap(200, 150);
      expect(c.doc.segments.last.a, 'p3');
    });

    test('textures apply to closed shapes only; eraser deletes', () {
      final c = DrawingController(square())..setMode(EditorMode.texture);
      c.material = 'grass';
      c.tap(50, 50);
      expect(c.doc.shape('b')!.material, 'grass');
      c.clearMaterial('b');
      expect(c.doc.shape('b')!.material, isNull);
      c.reopenShape('b');
      c.finishChain();
      expect(c.applyMaterial('b', 'brick'), isFalse);
      expect(c.takeMessage(), contains('closed shapes'));
      c.setMode(EditorMode.eraser);
      c.tap(100, 100);
      expect(c.doc.point('p3'), isNull);
    });

    test('symbols: place, rotate, resize, duplicate, move', () {
      final c = DrawingController(const DrawingDoc())..setMode(EditorMode.symbol);
      c.symbolType = 'tree';
      c.tap(50, 50);
      final id = c.selection!.id;
      c.updateSymbol(id, rotation: 375, size: 60);
      expect(c.doc.symbol(id)!.rotation, 15);
      expect(c.doc.symbol(id)!.size, 60);
      final dup = c.duplicateSymbol(id)!;
      expect(c.doc.symbols, hasLength(2));
      c.setMode(EditorMode.select);
      c.startDrag(70, 70); // the copy is on top
      c.dragTo(100, 70);
      c.endDrag();
      expect(c.doc.symbol(dup)!.x, 100);
      expect(c.doc.symbol(id)!.x, 50);
      c.undo();
      expect(c.doc.symbol(dup)!.x, 70);
    });

    test('dragging a selected wall label stores an offset; dragging a selected shape moves it', () {
      final c = DrawingController(square())..setMode(EditorMode.select);
      c.tap(50, 1); // select s1
      expect(c.selection!.type, SelectionType.segment);
      c.startDrag(50, 0);
      c.dragTo(50, -25);
      c.endDrag();
      expect(c.doc.segment('s1')!.labelOffset, const Offset(0, -25));
      expect(c.doc.point('p1')!.offset, Offset.zero);
      c.tap(50, 50);
      expect(c.selection!.type, SelectionType.shape);
      c.startDrag(50, 50);
      c.dragTo(60, 70);
      c.endDrag();
      expect(c.doc.point('p1')!.offset, const Offset(10, 20));
      // Area labels are moved with the Measure tool.
      c.setMode(EditorMode.measure);
      c.tap(60, 70);
      expect(c.selection!.type, SelectionType.shape);
      c.startDrag(60, 70);
      c.dragTo(60, 90);
      c.endDrag();
      expect(c.doc.shape('b')!.labelOffset, const Offset(0, 20));
      expect(c.doc.point('p1')!.offset, const Offset(10, 20));
    });

    test('deleting a point keeps the outline connected', () {
      final c = DrawingController(square())..setMode(EditorMode.select);
      c.tap(100, 100);
      c.deleteSelection();
      expect(c.doc.segmentBetween('p2', 'p4'), isNotNull);
    });
  });

  group('SVG export', () {
    test('renders textures, line styles and symbols safely', () {
      final d = square().copyWith(
        shapes: [square().shapes.first.copyWith(material: 'brick', label: '<script>x</script>')],
        segments: [for (final s in square().segments) s.id == 's2' ? s.copyWith(style: 'fence') : s],
        symbols: [const DSymbol('y', 'door', 50, 50, rotation: 90, size: 20, label: '" onload="x')],
      );
      final svg = exportSvg(d);
      expect(svg, contains('clip-path="url(#clip0)"'));
      expect(svg, contains('stroke-dasharray="6 3"'));
      expect(svg, contains('rotate(90)'));
      expect(svg, contains('&lt;script&gt;'));
      expect(svg, isNot(matches(RegExp(r'<script|\son\w+\s*=\s*"|javascript:|<foreignObject|href=', caseSensitive: false))));
    });

    test('catalogue is loaded', () {
      expect(Catalog.current.materials.length, greaterThan(10));
      expect(Catalog.current.symbol('north_arrow'), isNotNull);
    });
  });
}
