/**
 * Drawing document (schemaVersion 1 or 2) — see docs/drawing-format.md.
 * Version 2 adds styling (materials, fill patterns, line styles), symbols,
 * display units and label offsets. Version 1 documents remain valid as-is;
 * migrateDrawing() upgrades them losslessly.
 * Screen coordinates are only for layout. Physical areas come from:
 *   1. a manually entered shape area,
 *   2. a validated scale (reference segment with a measured length), or
 *   3. a triangle whose three edges all have measured lengths (Heron's formula).
 * Otherwise the area is reported as not computable (null).
 */
import { AreaUnit, LengthUnit, areaUnitFor, round } from '../common/utils/units';
import { DRAWING_MATERIALS, DRAWING_SYMBOLS, FILL_PATTERNS, LINE_STYLES } from '../catalog/catalog';

export interface DrawingPoint { id: string; x: number; y: number }
export interface Offset2 { dx: number; dy: number }
export interface DrawingSegment { id: string; a: string; b: string; length?: number | null; label?: string | null; style?: string | null; labelOffset?: Offset2 | null }
export interface ShapeStyle { material?: string | null; fillColor?: string | null; fillOpacity?: number | null; pattern?: string | null; borderColor?: string | null; borderWidth?: number | null; lineStyle?: string | null }
export interface DrawingShape extends ShapeStyle { id: string; kind: 'boundary' | 'room' | 'section'; pointIds: string[]; closed: boolean; label?: string | null; manualArea?: number | null; labelOffset?: Offset2 | null }
export interface DrawingAnnotation { id: string; x: number; y: number; text: string; fontSize?: number | null; color?: string | null }
export interface DrawingSymbolItem { id: string; type: string; x: number; y: number; rotation: number; size: number; label?: string | null }
export interface DrawingScale { referenceSegmentId: string; pixelsPerUnit: number }
export type LengthDisplay = 'FT' | 'FT_IN' | 'IN' | 'M';
export type AreaDisplay = 'SQFT' | 'SQM' | 'CENT' | 'ACRE';
export interface DrawingDoc {
  schemaVersion: 1 | 2;
  unit: LengthUnit;
  points: DrawingPoint[];
  segments: DrawingSegment[];
  shapes: DrawingShape[];
  annotations: DrawingAnnotation[];
  symbols?: DrawingSymbolItem[];
  display?: { lengthUnit?: LengthDisplay; areaUnit?: AreaDisplay } | null;
  scale?: DrawingScale | null;
}

/** Upgrade any supported document to the current schema without losing data. */
export function migrateDrawing(doc: DrawingDoc): DrawingDoc {
  if (doc.schemaVersion === 2) return { ...doc, symbols: doc.symbols ?? [] };
  return { ...doc, schemaVersion: 2, symbols: [] };
}

export type AreaSource = 'manual' | 'scale' | 'measured_edges' | null;
export interface ShapeArea { shapeId: string; area: number | null; source: AreaSource }

const LIMITS = { points: 2000, segments: 4000, shapes: 200, annotations: 500, symbols: 500, coord: 1e6, length: 1e5, area: 1e9 };
const COLOR = /^#[0-9A-Fa-f]{6}$/;
const MATERIAL_IDS = new Set(DRAWING_MATERIALS.map((m) => m.id));
const PATTERN_IDS = new Set(FILL_PATTERNS.map((m) => m.id));
const LINE_IDS = new Set(LINE_STYLES.map((m) => m.id));
const SYMBOL_IDS = new Set(DRAWING_SYMBOLS.map((m) => m.id));
const ID = /^[A-Za-z0-9_-]{1,40}$/;
const finite = (n: unknown): n is number => typeof n === 'number' && Number.isFinite(n);

export function validateDrawing(input: unknown): { ok: true; doc: DrawingDoc } | { ok: false; errors: string[] } {
  const e: string[] = [];
  const d = input as Partial<DrawingDoc>;
  if (!d || typeof d !== 'object') return { ok: false, errors: ['drawing must be an object'] };
  if (d.schemaVersion !== 1 && d.schemaVersion !== 2) e.push('schemaVersion must be 1 or 2');
  const v2 = d.schemaVersion === 2;
  if (v2 && d.symbols !== undefined && !Array.isArray(d.symbols)) e.push('symbols must be an array');
  else if (v2 && (d.symbols?.length ?? 0) > LIMITS.symbols) e.push(`too many symbols (max ${LIMITS.symbols})`);
  if (d.unit !== 'FT' && d.unit !== 'M') e.push('unit must be FT or M');
  for (const k of ['points', 'segments', 'shapes', 'annotations'] as const) {
    if (!Array.isArray(d[k])) e.push(`${k} must be an array`);
    else if (d[k]!.length > LIMITS[k]) e.push(`too many ${k} (max ${LIMITS[k]})`);
  }
  if (e.length) return { ok: false, errors: e };

  const ids = new Set<string>();
  const uniq = (id: unknown, where: string) => {
    if (typeof id !== 'string' || !ID.test(id)) e.push(`${where}: invalid id`);
    else if (ids.has(id)) e.push(`${where}: duplicate id ${id}`);
    else ids.add(id);
  };
  const pts = new Map<string, DrawingPoint>();
  d.points!.forEach((p, i) => {
    uniq(p?.id, `points[${i}]`);
    if (!finite(p?.x) || !finite(p?.y) || Math.abs(p.x) > LIMITS.coord || Math.abs(p.y) > LIMITS.coord) e.push(`points[${i}]: invalid coordinates`);
    else pts.set(p.id, p);
  });
  const segs = new Map<string, DrawingSegment>();
  d.segments!.forEach((s, i) => {
    uniq(s?.id, `segments[${i}]`);
    if (!pts.has(s?.a) || !pts.has(s?.b) || s.a === s.b) e.push(`segments[${i}]: must join two different existing points`);
    if (s?.length != null && (!finite(s.length) || s.length <= 0 || s.length > LIMITS.length)) e.push(`segments[${i}]: length must be a positive number`);
    if (s?.label != null && (typeof s.label !== 'string' || s.label.length > 60)) e.push(`segments[${i}]: label too long`);
    if (v2) {
      if (s?.style != null && !LINE_IDS.has(s.style)) e.push(`segments[${i}]: unknown line style`);
      offsetOk(s?.labelOffset, `segments[${i}]`, e);
    }
    segs.set(s.id, s);
  });
  d.shapes!.forEach((s, i) => {
    uniq(s?.id, `shapes[${i}]`);
    if (!['boundary', 'room', 'section'].includes(s?.kind)) e.push(`shapes[${i}]: invalid kind`);
    if (!Array.isArray(s?.pointIds) || s.pointIds.length < 3 || s.pointIds.some((p) => !pts.has(p))) e.push(`shapes[${i}]: needs at least 3 existing points`);
    if (typeof s?.closed !== 'boolean') e.push(`shapes[${i}]: closed must be boolean`);
    if (s?.manualArea != null && (!finite(s.manualArea) || s.manualArea <= 0 || s.manualArea > LIMITS.area)) e.push(`shapes[${i}]: manualArea must be positive`);
    if (s?.label != null && (typeof s.label !== 'string' || s.label.length > 80)) e.push(`shapes[${i}]: label too long`);
    if (v2) {
      const w = `shapes[${i}]`;
      if (s?.material != null && !MATERIAL_IDS.has(s.material)) e.push(`${w}: unknown material`);
      if (s?.pattern != null && !PATTERN_IDS.has(s.pattern)) e.push(`${w}: unknown pattern`);
      if (s?.lineStyle != null && !LINE_IDS.has(s.lineStyle)) e.push(`${w}: unknown line style`);
      for (const k of ['fillColor', 'borderColor'] as const) if (s?.[k] != null && (typeof s[k] !== 'string' || !COLOR.test(s[k]!))) e.push(`${w}: ${k} must be #RRGGBB`);
      if (s?.fillOpacity != null && (!finite(s.fillOpacity) || s.fillOpacity < 0 || s.fillOpacity > 1)) e.push(`${w}: fillOpacity must be 0–1`);
      if (s?.borderWidth != null && (!finite(s.borderWidth) || s.borderWidth < 0 || s.borderWidth > 20)) e.push(`${w}: borderWidth must be 0–20`);
      offsetOk(s?.labelOffset, w, e);
    }
  });
  d.annotations!.forEach((a, i) => {
    uniq(a?.id, `annotations[${i}]`);
    if (!finite(a?.x) || !finite(a?.y)) e.push(`annotations[${i}]: invalid position`);
    if (typeof a?.text !== 'string' || !a.text.trim() || a.text.length > 200) e.push(`annotations[${i}]: text required (max 200)`);
    if (v2 && a?.fontSize != null && (!finite(a.fontSize) || a.fontSize < 6 || a.fontSize > 72)) e.push(`annotations[${i}]: fontSize must be 6–72`);
    if (v2 && a?.color != null && (typeof a.color !== 'string' || !COLOR.test(a.color))) e.push(`annotations[${i}]: color must be #RRGGBB`);
  });
  if (v2) (d.symbols ?? []).forEach((y, i) => {
    uniq(y?.id, `symbols[${i}]`);
    if (!SYMBOL_IDS.has(y?.type)) e.push(`symbols[${i}]: unknown symbol type`);
    if (!finite(y?.x) || !finite(y?.y) || Math.abs(y.x) > LIMITS.coord || Math.abs(y.y) > LIMITS.coord) e.push(`symbols[${i}]: invalid position`);
    if (!finite(y?.rotation) || Math.abs(y.rotation) > 3600) e.push(`symbols[${i}]: invalid rotation`);
    if (!finite(y?.size) || y.size <= 0 || y.size > 10_000) e.push(`symbols[${i}]: size must be positive`);
    if (y?.label != null && (typeof y.label !== 'string' || y.label.length > 60)) e.push(`symbols[${i}]: label too long`);
  });
  if (v2 && d.display != null) {
    if (typeof d.display !== 'object') e.push('display must be an object');
    else {
      if (d.display.lengthUnit != null && !['FT', 'FT_IN', 'IN', 'M'].includes(d.display.lengthUnit)) e.push('display.lengthUnit must be FT, FT_IN, IN or M');
      if (d.display.areaUnit != null && !['SQFT', 'SQM', 'CENT', 'ACRE'].includes(d.display.areaUnit)) e.push('display.areaUnit must be SQFT, SQM, CENT or ACRE');
    }
  }
  if (d.scale != null) {
    const ref = segs.get(d.scale.referenceSegmentId);
    if (!ref || ref.length == null) e.push('scale: reference segment must exist and have a measured length');
    else if (!finite(d.scale.pixelsPerUnit) || d.scale.pixelsPerUnit <= 0) e.push('scale: pixelsPerUnit must be positive');
    else {
      // The scale must agree with the reference segment it claims to come from.
      const px = dist(pts.get(ref.a)!, pts.get(ref.b)!);
      const expected = px / ref.length;
      if (Math.abs(expected - d.scale.pixelsPerUnit) / expected > 0.01) e.push('scale: pixelsPerUnit does not match the reference segment');
    }
  }
  return e.length ? { ok: false, errors: e.slice(0, 50) } : { ok: true, doc: d as DrawingDoc };
}

function offsetOk(o: unknown, where: string, e: string[]) {
  if (o == null) return;
  const v = o as Offset2;
  if (typeof v !== 'object' || !finite(v.dx) || !finite(v.dy) || Math.abs(v.dx) > 1e4 || Math.abs(v.dy) > 1e4) e.push(`${where}: invalid labelOffset`);
}

const dist = (a: { x: number; y: number }, b: { x: number; y: number }) => Math.hypot(a.x - b.x, a.y - b.y);

/** Shoelace formula on a polygon (any consistent unit). */
export function polygonArea(points: { x: number; y: number }[]): number {
  let s = 0;
  for (let i = 0; i < points.length; i++) {
    const p = points[i], q = points[(i + 1) % points.length];
    s += p.x * q.y - q.x * p.y;
  }
  return Math.abs(s) / 2;
}

/** Proper crossing of segments ab and cd (shared endpoints / touching do not count). */
export function segmentsCross(a: Pt, b: Pt, c: Pt, d: Pt): boolean {
  const o = (p: Pt, q: Pt, r: Pt) => (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x);
  const e = 1e-9;
  const o1 = o(a, b, c), o2 = o(a, b, d), o3 = o(c, d, a), o4 = o(c, d, b);
  return ((o1 > e && o2 < -e) || (o1 < -e && o2 > e)) && ((o3 > e && o4 < -e) || (o3 < -e && o4 > e));
}

/** True if any two non-adjacent edges of the closed outline cross. */
export function polygonSelfIntersects(pts: Pt[]): boolean {
  const n = pts.length;
  if (n < 4) return false;
  for (let i = 0; i < n; i++)
    for (let j = i + 1; j < n; j++) {
      if (j === i + 1 || (i === 0 && j === n - 1)) continue;
      if (segmentsCross(pts[i], pts[(i + 1) % n], pts[j], pts[(j + 1) % n])) return true;
    }
  return false;
}
type Pt = { x: number; y: number };

function edgeLength(doc: DrawingDoc, a: string, b: string): number | null {
  const s = doc.segments.find((x) => (x.a === a && x.b === b) || (x.a === b && x.b === a));
  return s?.length ?? null;
}

export function shapeArea(doc: DrawingDoc, shape: DrawingShape): ShapeArea {
  if (shape.manualArea != null) return { shapeId: shape.id, area: round(shape.manualArea), source: 'manual' };
  if (!shape.closed) return { shapeId: shape.id, area: null, source: null };
  const pts = shape.pointIds.map((id) => doc.points.find((p) => p.id === id)!);
  if (doc.scale) {
    // A crossing outline has no meaningful shoelace area: report it as not computable.
    if (polygonSelfIntersects(pts)) return { shapeId: shape.id, area: null, source: null };
    const px2 = polygonArea(pts);
    return { shapeId: shape.id, area: round(px2 / doc.scale.pixelsPerUnit ** 2), source: 'scale' };
  }
  if (pts.length === 3) {
    const [a, b, c] = [0, 1, 2].map((i) => edgeLength(doc, shape.pointIds[i], shape.pointIds[(i + 1) % 3]));
    if (a && b && c && a + b > c && a + c > b && b + c > a) {
      const s = (a + b + c) / 2;
      return { shapeId: shape.id, area: round(Math.sqrt(s * (s - a) * (s - b) * (s - c))), source: 'measured_edges' };
    }
  }
  return { shapeId: shape.id, area: null, source: null };
}

/** Per-shape areas plus the total of boundary shapes (null unless every boundary area is known). */
export function computeAreas(doc: DrawingDoc): { unit: AreaUnit; shapes: ShapeArea[]; totalBoundaryArea: number | null } {
  const shapes = doc.shapes.map((s) => shapeArea(doc, s));
  const boundaries = doc.shapes.filter((s) => s.kind === 'boundary').map((s) => shapes.find((a) => a.shapeId === s.id)!);
  const total = boundaries.length && boundaries.every((b) => b.area != null) ? round(boundaries.reduce((t, b) => t + b.area!, 0)) : null;
  return { unit: areaUnitFor(doc.unit), shapes, totalBoundaryArea: total };
}
