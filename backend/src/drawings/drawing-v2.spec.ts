import { computeAreas, migrateDrawing, validateDrawing, DrawingDoc } from './drawing-geometry';
import { drawingToSvg } from '../reports/drawing-svg';
import { formatArea, formatLength } from '../common/utils/units';
import { groupPhotos } from '../reports/report-document';

const v1: DrawingDoc = {
  schemaVersion: 1,
  unit: 'FT',
  points: [{ id: 'p1', x: 0, y: 0 }, { id: 'p2', x: 100, y: 0 }, { id: 'p3', x: 100, y: 50 }, { id: 'p4', x: 0, y: 50 }],
  segments: [{ id: 's1', a: 'p1', b: 'p2', length: 40 }, { id: 's2', a: 'p2', b: 'p3' }, { id: 's3', a: 'p3', b: 'p4' }, { id: 's4', a: 'p4', b: 'p1' }],
  shapes: [{ id: 'b1', kind: 'boundary', pointIds: ['p1', 'p2', 'p3', 'p4'], closed: true, label: 'Plot' }],
  annotations: [],
};

const v2 = (): DrawingDoc => ({
  ...migrateDrawing(v1),
  shapes: [{ ...v1.shapes[0], material: 'brick', fillOpacity: 0.4, labelOffset: { dx: 5, dy: -5 } }],
  segments: v1.segments.map((s, i) => (i === 0 ? { ...s, style: 'compound_wall' } : s)),
  symbols: [{ id: 'y1', type: 'north_arrow', x: 120, y: -10, rotation: 15, size: 30, label: 'North' }],
  display: { lengthUnit: 'FT_IN', areaUnit: 'CENT' },
});

describe('drawing schema v2', () => {
  it('keeps v1 documents valid and migrates them losslessly', () => {
    expect(validateDrawing(v1).ok).toBe(true);
    const m = migrateDrawing(v1);
    expect(m.schemaVersion).toBe(2);
    expect(m.symbols).toEqual([]);
    expect(m.points).toEqual(v1.points);
    expect(validateDrawing(m).ok).toBe(true);
    expect(computeAreas(m)).toEqual(computeAreas(v1));
  });

  it('accepts styled shapes, symbols and display units', () => {
    expect(validateDrawing(v2())).toEqual({ ok: true, doc: expect.anything() });
  });

  it('rejects unknown catalogue ids, bad colours and oversized values', () => {
    const d = v2();
    d.shapes[0].material = 'lava';
    d.shapes[0].fillColor = 'red;background:url(x)';
    d.segments[1].style = 'nope';
    d.symbols![0].type = 'script';
    d.symbols!.push({ id: 'y2', type: 'tree', x: 0, y: 0, rotation: 0, size: -1 });
    d.display = { lengthUnit: 'YD' as never };
    const r = validateDrawing(d);
    expect(r.ok).toBe(false);
    const errs = (r as { errors: string[] }).errors.join('\n');
    for (const m of ['unknown material', 'fillColor', 'unknown line style', 'unknown symbol type', 'size must be positive', 'display.lengthUnit']) expect(errs).toContain(m);
  });

  it('does not let symbols or styling change areas (no pixel-based physical area)', () => {
    expect(computeAreas(v2()).totalBoundaryArea).toBeNull();
  });

  it('renders a safe SVG with patterns, dashes and symbols', () => {
    const d = v2();
    d.shapes[0].label = '<script>alert(1)</script>';
    d.symbols![0].label = '" onload="x';
    const svg = drawingToSvg(d)!;
    expect(svg).toContain('clip-path="url(#clip0)"');
    expect(svg).toContain('stroke-width="4.5"');
    expect(svg).toContain('rotate(15)');
    expect(svg).not.toMatch(/<script|\son\w+\s*=\s*"|javascript:|<foreignObject|xlink:href|href=/i);
    expect(svg).toContain("&quot; onload=&quot;x");
    expect(svg).toContain('&lt;script&gt;');
  });

  it('caps pattern detail on very large shapes', () => {
    const d = v2();
    d.points = d.points.map((p) => ({ ...p, x: p.x * 500, y: p.y * 500 }));
    expect(drawingToSvg(d)!.length).toBeLessThan(400_000);
  });
});

describe('unit display', () => {
  it('formats lengths', () => {
    expect(formatLength(12.5, 'FT', 'FT_IN')).toBe(`12' 6"`);
    expect(formatLength(12.99, 'FT', 'FT_IN')).toBe(`13' 0"`);
    expect(formatLength(10, 'FT', 'IN')).toBe('120 in');
    expect(formatLength(10, 'FT', 'M')).toBe('3.05 m');
    expect(formatLength(3, 'M', 'FT')).toBe('9.84 ft');
    expect(formatLength(3, 'M')).toBe('3 m');
  });
  it('formats areas', () => {
    expect(formatArea(435.6, 'SQFT', 'CENT')).toBe('1 cents');
    expect(formatArea(43560, 'SQFT', 'ACRE')).toBe('1 acres');
    expect(formatArea(100, 'SQM', 'SQFT')).toBe('1076.39 sq ft');
    expect(formatArea(1200, 'SQFT')).toBe('1200 sq ft');
  });
});

describe('report photo grouping', () => {
  const ph = (photoCategory: string | null) => ({ category: 'SITE_PHOTO', image: Buffer.alloc(0), mime: 'image/png', photoCategory });
  it('orders by report order and puts legacy photos under Unclassified', () => {
    const g = groupPhotos([ph('INTERIORS'), ph(null), ph('FRONT_EXTERIOR'), ph('ROAD_ACCESS'), ph('FRONT_EXTERIOR')]);
    expect(g.map((x) => [x.label, x.photos.length])).toEqual([['Front Exterior', 2], ['Road & Access Way', 1], ['Interiors', 1], ['Unclassified', 1]]);
  });
});

describe('self-intersecting outlines', () => {
  it('never reports a scale area for a crossing (bow-tie) outline', () => {
    const d: DrawingDoc = {
      ...v1,
      points: [{ id: 'p1', x: 0, y: 0 }, { id: 'p2', x: 100, y: 0 }, { id: 'p3', x: 0, y: 50 }, { id: 'p4', x: 100, y: 50 }],
      scale: { referenceSegmentId: 's1', pixelsPerUnit: 2.5 },
    };
    expect(computeAreas(d).shapes[0]).toEqual({ shapeId: 'b1', area: null, source: null });
    expect(computeAreas({ ...v1, scale: { referenceSegmentId: 's1', pixelsPerUnit: 2.5 } }).shapes[0].area).toBe(800);
  });
});
