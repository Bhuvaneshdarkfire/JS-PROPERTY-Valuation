import 'package:dpb_field/features/drawing/drawing_controller.dart';
import 'package:dpb_field/features/drawing/drawing_model.dart';
import 'package:dpb_field/features/drawing/drawing_painter.dart';
import 'package:flutter_test/flutter_test.dart';

DrawingDoc square() => DrawingDoc.fromJson({
      'unit': 'FT',
      'points': [
        {'id': 'p1', 'x': 0, 'y': 0}, {'id': 'p2', 'x': 100, 'y': 0}, {'id': 'p3', 'x': 100, 'y': 100}, {'id': 'p4', 'x': 0, 'y': 100},
      ],
      'segments': [
        {'id': 's1', 'a': 'p1', 'b': 'p2', 'length': 40}, {'id': 's2', 'a': 'p2', 'b': 'p3'}, {'id': 's3', 'a': 'p3', 'b': 'p4'}, {'id': 's4', 'a': 'p4', 'b': 'p1'},
      ],
      'shapes': [
        {'id': 'b', 'kind': 'boundary', 'pointIds': ['p1', 'p2', 'p3', 'p4'], 'closed': true},
      ],
      'annotations': [],
    });

void main() {
  group('DrawingDoc', () {
    test('no area without scale or manual input', () => expect(square().totalBoundaryArea, isNull));

    test('validated scale gives physical area', () {
      final d = square();
      final scaled = d.copyWith(scale: d.scaleFrom('s1'));
      expect(scaled.scale!.pixelsPerUnit, 2.5);
      expect(scaled.totalBoundaryArea, 1600);
    });

    test('scale follows its reference segment when points move', () {
      final d = square();
      var s = d.copyWith(scale: d.scaleFrom('s1'));
      s = s.copyWith(points: [for (final p in s.points) p.id == 'p2' ? p.moved(200, 0) : p]);
      expect(s.scale!.pixelsPerUnit, 5); // 200px / 40ft
    });

    test('manual area wins', () {
      final d = square();
      final m = d.copyWith(shapes: [d.shapes.first.copyWith(manualArea: 1550)]);
      expect(m.areaOf(m.shapes.first).source, AreaSource.manual);
      expect(m.totalBoundaryArea, 1550);
    });

    test('measured triangle uses Heron', () {
      final d = DrawingDoc.fromJson({
        'unit': 'M',
        'points': [{'id': 'a', 'x': 0, 'y': 0}, {'id': 'b', 'x': 50, 'y': 0}, {'id': 'c', 'x': 0, 'y': 30}],
        'segments': [{'id': 'ab', 'a': 'a', 'b': 'b', 'length': 4}, {'id': 'bc', 'a': 'b', 'b': 'c', 'length': 5}, {'id': 'ca', 'a': 'c', 'b': 'a', 'length': 3}],
        'shapes': [{'id': 't', 'kind': 'boundary', 'pointIds': ['a', 'b', 'c'], 'closed': true}],
      });
      expect(d.totalBoundaryArea, 6);
      expect(d.areaUnit, 'sq m');
    });

    test('json round trip', () {
      final d = square().copyWith(annotations: [const DAnnotation('n1', 5, 5, 'North')]);
      expect(DrawingDoc.fromJson(d.toJson()).toJson(), d.toJson());
      expect(d.toJson()['schemaVersion'], 2);
    });

    test('svg export escapes text', () {
      final svg = exportSvg(square().copyWith(annotations: [const DAnnotation('n1', 5, 5, '<b>&')]));
      expect(svg, contains('&lt;b&gt;&amp;'));
      expect(svg, startsWith('<svg'));
    });
  });

  group('DrawingController', () {
    test('draws a closed boundary by tapping back on the first point', () {
      final c = DrawingController(const DrawingDoc());
      c.tap(0, 0);
      c.tap(100, 0);
      c.tap(100, 100);
      c.tap(0, 100);
      final shapeId = c.tap(2, 2); // within snap radius of first point
      expect(shapeId, isNotNull);
      expect(c.doc.points, hasLength(4));
      expect(c.doc.segments, hasLength(4));
      expect(c.doc.shapes.single.kind, ShapeKind.boundary);
      expect(c.chain, isEmpty);
    });

    test('second closed shape becomes a room', () {
      final c = DrawingController(square());
      for (final p in [[10.0, 10.0], [50.0, 10.0], [50.0, 50.0]]) {
        c.tap(p[0], p[1]);
      }
      c.tap(10, 10);
      expect(c.doc.shapes.last.kind, ShapeKind.room);
    });

    test('undo / redo', () {
      final c = DrawingController(const DrawingDoc());
      c.tap(0, 0);
      c.tap(100, 0);
      expect(c.doc.segments, hasLength(1));
      c.undo();
      expect(c.doc.segments, isEmpty);
      c.redo();
      expect(c.doc.segments, hasLength(1));
    });

    test('deleting a point removes dependent segments and degenerate shapes', () {
      final c = DrawingController(square())..setMode(EditorMode.select);
      c.tap(100, 100);
      expect(c.selection?.id, 'p3');
      c.deleteSelection();
      expect(c.doc.points, hasLength(3));
      expect(c.doc.segments.where((s) => s.a == 'p3' || s.b == 'p3'), isEmpty);
      expect(c.doc.shapes.single.pointIds, ['p1', 'p2', 'p4']);
    });

    test('dragging a point is one undo step', () {
      final c = DrawingController(square())..setMode(EditorMode.select);
      c.startDrag(0, 0);
      c.dragTo(10, 10);
      c.dragTo(20, 20);
      c.endDrag();
      expect(c.doc.point('p1')!.x, 20);
      c.undo();
      expect(c.doc.point('p1')!.x, 0);
    });

    test('scale requires a measured segment', () {
      final c = DrawingController(square());
      expect(c.setScaleFrom('s2'), isFalse);
      expect(c.setScaleFrom('s1'), isTrue);
      expect(c.doc.totalBoundaryArea, 1600);
    });
  });
}
