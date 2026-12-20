import { computeAreas, DrawingDoc, polygonArea, validateDrawing } from './drawing-geometry';

const square = (extra: Partial<DrawingDoc> = {}): DrawingDoc => ({
  schemaVersion: 1,
  unit: 'FT',
  points: [ { id: 'p1', x: 0, y: 0 }, { id: 'p2', x: 100, y: 0 }, { id: 'p3', x: 100, y: 100 }, { id: 'p4', x: 0, y: 100 } ],
  segments: [
    { id: 's1', a: 'p1', b: 'p2', length: 40 }, { id: 's2', a: 'p2', b: 'p3', length: 40 },
    { id: 's3', a: 'p3', b: 'p4' }, { id: 's4', a: 'p4', b: 'p1' },
  ],
  shapes: [{ id: 'b1', kind: 'boundary', pointIds: ['p1', 'p2', 'p3', 'p4'], closed: true, label: 'Plot' }],
  annotations: [{ id: 'n1', x: 10, y: 10, text: 'North' }],
  ...extra,
});

describe('drawing geometry', () => {
  it('validates a well-formed drawing', () => expect(validateDrawing(square()).ok).toBe(true));

  it('rejects dangling references and duplicate ids', () => {
    const bad = square({ segments: [{ id: 's1', a: 'p1', b: 'nope' }, { id: 's1', a: 'p1', b: 'p2' }] });
    const r = validateDrawing(bad);
    expect(r.ok).toBe(false);
    if (!r.ok) expect(r.errors.join(' ')).toMatch(/existing points|duplicate/);
  });

  it('never infers area from pixels without a scale or manual area', () => {
    expect(computeAreas(square()).totalBoundaryArea).toBeNull();
  });

  it('uses a validated scale', () => {
    const doc = square({ scale: { referenceSegmentId: 's1', pixelsPerUnit: 2.5 } }); // 100px = 40ft
    expect(validateDrawing(doc).ok).toBe(true);
    expect(computeAreas(doc)).toMatchObject({ unit: 'SQFT', totalBoundaryArea: 1600 });
  });

  it('rejects a scale that disagrees with its reference segment', () => {
    expect(validateDrawing(square({ scale: { referenceSegmentId: 's1', pixelsPerUnit: 3 } })).ok).toBe(false);
  });

  it('prefers manual area', () => {
    const doc = square();
    doc.shapes[0].manualArea = 1550;
    expect(computeAreas(doc).shapes[0]).toEqual({ shapeId: 'b1', area: 1550, source: 'manual' });
  });

  it('computes measured triangles with Heron', () => {
    const doc: DrawingDoc = {
      schemaVersion: 1, unit: 'M',
      points: [{ id: 'a', x: 0, y: 0 }, { id: 'b', x: 50, y: 0 }, { id: 'c', x: 0, y: 30 }],
      segments: [{ id: 'ab', a: 'a', b: 'b', length: 4 }, { id: 'bc', a: 'b', b: 'c', length: 5 }, { id: 'ca', a: 'c', b: 'a', length: 3 }],
      shapes: [{ id: 't', kind: 'boundary', pointIds: ['a', 'b', 'c'], closed: true }],
      annotations: [],
    };
    expect(computeAreas(doc)).toMatchObject({ unit: 'SQM', totalBoundaryArea: 6 });
  });

  it('shoelace', () => expect(polygonArea([{ x: 0, y: 0 }, { x: 4, y: 0 }, { x: 4, y: 3 }])).toBe(6));
});
