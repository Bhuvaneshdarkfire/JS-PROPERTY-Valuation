import { computeAreas, DrawingDoc, DrawingShape } from '../drawings/drawing-geometry';
import { DRAWING_MATERIALS, DRAWING_SYMBOLS, FILL_PATTERNS, LINE_STYLES, SymbolPrimitive } from '../catalog/catalog';
import { formatArea, formatLength } from '../common/utils/units';

/**
 * Server-side SVG rendition of a drawing document (same look as the mobile export).
 * Output is built only from validated numbers, catalogue ids and escaped text:
 * no scripts, event handlers, external references or raw user markup can appear.
 */
const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;');
const n = (v: number) => (Math.round(v * 100) / 100).toString();
const COLOR = /^#[0-9A-Fa-f]{6}$/;
const color = (c: unknown, fallback: string) => (typeof c === 'string' && COLOR.test(c) ? c : fallback);
const clamp = (v: unknown, lo: number, hi: number, fallback: number) => (typeof v === 'number' && Number.isFinite(v) ? Math.min(hi, Math.max(lo, v)) : fallback);

const LEGACY_FILL: Record<string, { fill: string; opacity: number; pattern: string; border: string; width: number; line: string }> = {
  boundary: { fill: '#DBEAFE', opacity: 0.35, pattern: 'none', border: '#2563EB', width: 2.5, line: 'property_boundary' },
  room: { fill: '#CCFBF1', opacity: 0.55, pattern: 'none', border: '#0D9488', width: 2, line: 'interior_wall' },
  section: { fill: '#FEF3C7', opacity: 0.55, pattern: 'none', border: '#D97706', width: 2, line: 'interior_wall' },
};

/** Effective style of a shape: explicit overrides > material > kind defaults. */
export function shapeStyle(s: DrawingShape) {
  const base = LEGACY_FILL[s.kind] ?? LEGACY_FILL.section;
  const m = DRAWING_MATERIALS.find((x) => x.id === s.material);
  return {
    fill: color(s.fillColor, m?.fill ?? base.fill),
    opacity: clamp(s.fillOpacity, 0, 1, m?.opacity ?? base.opacity),
    pattern: FILL_PATTERNS.find((p) => p.id === (s.pattern ?? m?.pattern ?? base.pattern)) ?? FILL_PATTERNS[0],
    border: color(s.borderColor, m?.border ?? base.border),
    borderWidth: clamp(s.borderWidth, 0, 20, m?.borderWidth ?? base.width),
    lineStyle: LINE_STYLES.find((l) => l.id === (s.lineStyle ?? m?.lineStyle)) ?? null,
  };
}

const MAX_TILES_PER_SHAPE = 1500;

function patternMarkup(ps: { x: number; y: number }[], pat: (typeof FILL_PATTERNS)[number], stroke: string): string {
  if (!pat.tile.length) return '';
  const xs = ps.map((p) => p.x), ys = ps.map((p) => p.y);
  const x0 = Math.min(...xs), y0 = Math.min(...ys), x1 = Math.max(...xs), y1 = Math.max(...ys);
  let size = pat.size;
  const cells = ((x1 - x0) / size + 1) * ((y1 - y0) / size + 1);
  if (cells > MAX_TILES_PER_SHAPE) size *= Math.sqrt(cells / MAX_TILES_PER_SHAPE);
  const k = size / pat.size;
  const out: string[] = [];
  for (let ty = Math.floor(y0 / size) * size; ty < y1; ty += size)
    for (let tx = Math.floor(x0 / size) * size; tx < x1; tx += size)
      for (const t of pat.tile) {
        if (t[0] === 'l') out.push(`M${n(tx + t[1] * k)} ${n(ty + t[2] * k)}L${n(tx + t[3] * k)} ${n(ty + t[4] * k)}`);
        else if (t[0] === 'p') {
          const c = t.slice(1) as number[];
          out.push(c.reduce((a, v, i) => a + (i % 2 ? `${n(ty + v * k)}` : `${i ? 'L' : 'M'}${n(tx + v * k)} `), ''));
        } else if (t[0] === 'c') {
          const r = t[3] * k;
          out.push(`M${n(tx + t[1] * k - r)} ${n(ty + t[2] * k)}a${n(r)} ${n(r)} 0 1 0 ${n(2 * r)} 0a${n(r)} ${n(r)} 0 1 0 ${n(-2 * r)} 0`);
        }
      }
  return `<path d="${out.join('')}" fill="none" stroke="${stroke}" stroke-width="0.8" stroke-opacity="0.55"/>`;
}

function symbolMarkup(parts: SymbolPrimitive[], stroke: string): string {
  const o: string[] = [];
  for (const p of parts) {
    switch (p[0]) {
      case 'l': o.push(`<line x1="${n(p[1])}" y1="${n(p[2])}" x2="${n(p[3])}" y2="${n(p[4])}"/>`); break;
      case 'r': o.push(`<rect x="${n(p[1])}" y="${n(p[2])}" width="${n(p[3])}" height="${n(p[4])}" fill="none"/>`); break;
      case 'c': o.push(`<circle cx="${n(p[1])}" cy="${n(p[2])}" r="${n(p[3])}" fill="none"/>`); break;
      case 'f': {
        const c = p.slice(1) as number[];
        const pts: string[] = [];
        for (let i = 0; i + 1 < c.length; i += 2) pts.push(`${n(c[i])},${n(c[i + 1])}`);
        o.push(`<polygon points="${pts.join(' ')}" fill="${stroke}"/>`);
        break;
      }
      case 'a': {
        const [, cx, cy, r, start, sweep] = p;
        const a0 = (start * Math.PI) / 180, a1 = ((start + sweep) * Math.PI) / 180;
        o.push(`<path d="M${n(cx + r * Math.cos(a0))} ${n(cy + r * Math.sin(a0))}A${n(r)} ${n(r)} 0 ${Math.abs(sweep) > 180 ? 1 : 0} ${sweep > 0 ? 1 : 0} ${n(cx + r * Math.cos(a1))} ${n(cy + r * Math.sin(a1))}" fill="none"/>`);
        break;
      }
      case 't': o.push(`<text x="${n(p[1])}" y="${n(p[2] + 0.25)}" font-size="0.7" text-anchor="middle" fill="${stroke}" stroke="none" font-weight="bold">${esc(p[3])}</text>`); break;
    }
  }
  return o.join('');
}

export function drawingToSvg(doc: DrawingDoc): string | null {
  if (!doc.points?.length) return null;
  const symbols = doc.symbols ?? [];
  const xs = [...doc.points.map((p) => p.x), ...doc.annotations.map((a) => a.x), ...symbols.map((s) => s.x)];
  const ys = [...doc.points.map((p) => p.y), ...doc.annotations.map((a) => a.y), ...symbols.map((s) => s.y)];
  const pad = 60;
  const minX = Math.min(...xs) - pad, minY = Math.min(...ys) - pad;
  const w = Math.max(...xs) - minX + pad, h = Math.max(...ys) - minY + pad;
  const pt = new Map(doc.points.map((p) => [p.id, p]));
  const areas = computeAreas(doc);
  const lenDisplay = doc.display?.lengthUnit, areaDisplay = doc.display?.areaUnit;
  const out: string[] = [`<svg xmlns="http://www.w3.org/2000/svg" viewBox="${n(minX)} ${n(minY)} ${n(w)} ${n(h)}" width="${n(w)}" height="${n(h)}">`];
  out.push(`<rect x="${n(minX)}" y="${n(minY)}" width="${n(w)}" height="${n(h)}" fill="#ffffff"/>`);
  const defs: string[] = [];
  const body: string[] = [];
  const labels: string[] = [];

  doc.shapes.forEach((s, idx) => {
    const ps = s.pointIds.map((id) => pt.get(id)!).filter(Boolean);
    if (ps.length < 3) return;
    const st = shapeStyle(s);
    const poly = ps.map((p) => `${n(p.x)},${n(p.y)}`).join(' ');
    if (s.closed) {
      if (st.opacity > 0) body.push(`<polygon points="${poly}" fill="${st.fill}" fill-opacity="${n(st.opacity)}" stroke="none"/>`);
      const pm = patternMarkup(ps, st.pattern, st.border);
      if (pm) {
        defs.push(`<clipPath id="clip${idx}"><polygon points="${poly}"/></clipPath>`);
        body.push(`<g clip-path="url(#clip${idx})">${pm}</g>`);
      }
    }
    const cx = ps.reduce((t, p) => t + p.x, 0) / ps.length + (s.labelOffset?.dx ?? 0);
    const cy = ps.reduce((t, p) => t + p.y, 0) / ps.length + (s.labelOffset?.dy ?? 0);
    const a = areas.shapes.find((x) => x.shapeId === s.id)?.area;
    const label = [s.label, a != null ? formatArea(a, areas.unit, areaDisplay) : null].filter(Boolean).join(' - ');
    if (label) labels.push(`<text x="${n(cx)}" y="${n(cy)}" text-anchor="middle" font-size="13" font-weight="bold" fill="#0F172A">${esc(label)}</text>`);
  });

  // Edge styling: a segment's own style wins, else the style of a shape it belongs to.
  const edgeStyle = new Map<string, ReturnType<typeof shapeStyle>>();
  for (const s of doc.shapes) {
    const st = shapeStyle(s);
    for (let i = 0; i < s.pointIds.length; i++) {
      const a = s.pointIds[i], b = s.pointIds[(i + 1) % s.pointIds.length];
      if (!s.closed && i === s.pointIds.length - 1) break;
      edgeStyle.set([a, b].sort().join('|'), st);
    }
  }
  for (const s of doc.segments) {
    const a = pt.get(s.a), b = pt.get(s.b);
    if (!a || !b) continue;
    const ls = LINE_STYLES.find((l) => l.id === s.style);
    const es = edgeStyle.get([s.a, s.b].sort().join('|'));
    const strokeColor = ls?.color ?? es?.lineStyle?.color ?? es?.border ?? '#1E3A8A';
    const width = ls?.width ?? es?.borderWidth ?? 2.5;
    const dash = (ls ?? es?.lineStyle)?.dash;
    body.push(`<line x1="${n(a.x)}" y1="${n(a.y)}" x2="${n(b.x)}" y2="${n(b.y)}" stroke="${strokeColor}" stroke-width="${n(width)}"${dash ? ` stroke-dasharray="${dash.map(n).join(' ')}"` : ''} stroke-linecap="round"/>`);
    const label = [s.label, s.length != null ? formatLength(s.length, doc.unit, lenDisplay) : null].filter(Boolean).join(' · ');
    if (label) labels.push(`<text x="${n((a.x + b.x) / 2 + (s.labelOffset?.dx ?? 0))}" y="${n((a.y + b.y) / 2 - 6 + (s.labelOffset?.dy ?? 0))}" text-anchor="middle" font-size="12" fill="#0F172A">${esc(label)}</text>`);
  }
  for (const p of doc.points) body.push(`<circle cx="${n(p.x)}" cy="${n(p.y)}" r="3.5" fill="#2563EB"/>`);
  for (const y of symbols) {
    const def = DRAWING_SYMBOLS.find((d) => d.id === y.type);
    if (!def) continue;
    const half = clamp(y.size, 1, 10_000, 24) / 2;
    body.push(`<g transform="translate(${n(y.x)} ${n(y.y)}) rotate(${n(clamp(y.rotation, -3600, 3600, 0))}) scale(${n(half)})" stroke="${def.color}" stroke-width="${n(1.6 / half)}" fill="none">${symbolMarkup(def.parts, def.color)}</g>`);
    if (y.label) labels.push(`<text x="${n(y.x)}" y="${n(y.y + half + 12)}" text-anchor="middle" font-size="11" fill="#334155">${esc(y.label)}</text>`);
  }
  for (const a of doc.annotations)
    labels.push(`<text x="${n(a.x)}" y="${n(a.y)}" text-anchor="middle" font-size="${n(clamp(a.fontSize, 6, 72, 14))}" font-style="italic" fill="${color(a.color, '#B42318')}">${esc(a.text)}</text>`);

  if (defs.length) out.push(`<defs>${defs.join('')}</defs>`);
  out.push(...body, ...labels, '</svg>');
  return out.join('');
}
