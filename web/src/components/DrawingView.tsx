import type { DrawingDoc } from '../lib/types'
import { fmtNum, unitLabel } from '../lib/format'

const FILL = { boundary: '#EFECE6', room: '#F9ECE7', section: '#FDF6EA' } as const

/**
 * Read-only SVG rendering of a drawing. Only engineer-entered lengths and the
 * server-computed area are shown; nothing is derived from screen coordinates.
 */
export function DrawingView({ doc, className }: { doc: DrawingDoc; className?: string }) {
  if (!doc?.points?.length) return <p className="text-sm text-muted">Empty drawing.</p>
  const xs = [...doc.points.map((p) => p.x), ...(doc.annotations ?? []).map((a) => a.x)]
  const ys = [...doc.points.map((p) => p.y), ...(doc.annotations ?? []).map((a) => a.y)]
  const pad = 50
  const minX = Math.min(...xs) - pad, minY = Math.min(...ys) - pad
  const w = Math.max(...xs) - minX + pad, h = Math.max(...ys) - minY + pad
  const pt = new Map(doc.points.map((p) => [p.id, p]))
  const lu = unitLabel(doc.unit), au = doc.unit === 'FT' ? 'sq ft' : 'sq m'
  return (
    <svg viewBox={`${minX} ${minY} ${w} ${h}`} className={className} role="img" aria-label="Property drawing">
      <rect x={minX} y={minY} width={w} height={h} fill="#fff" />
      {doc.shapes.map((s) => {
        const ps = s.pointIds.map((id) => pt.get(id)).filter(Boolean) as { x: number; y: number }[]
        if (ps.length < 3) return null
        const cx = ps.reduce((t, p) => t + p.x, 0) / ps.length, cy = ps.reduce((t, p) => t + p.y, 0) / ps.length
        const label = [s.label, s.manualArea != null ? `${fmtNum(s.manualArea)} ${au}` : null].filter(Boolean).join(' – ')
        return (
          <g key={s.id}>
            <polygon points={ps.map((p) => `${p.x},${p.y}`).join(' ')} fill={FILL[s.kind] ?? '#eee'} />
            {label && <text x={cx} y={cy} textAnchor="middle" fontSize={13} fontWeight={700} fill="#1C1917">{label}</text>}
          </g>
        )
      })}
      {doc.segments.map((s) => {
        const a = pt.get(s.a), b = pt.get(s.b)
        if (!a || !b) return null
        const label = [s.label, s.length != null ? `${fmtNum(s.length, 2)} ${lu}` : null].filter(Boolean).join(' · ')
        return (
          <g key={s.id}>
            <line x1={a.x} y1={a.y} x2={b.x} y2={b.y} stroke="#1C1917" strokeWidth={2.5} />
            {label && <text x={(a.x + b.x) / 2} y={(a.y + b.y) / 2 - 6} textAnchor="middle" fontSize={12} fill="#1C1917">{label}</text>}
          </g>
        )
      })}
      {doc.points.map((p) => <circle key={p.id} cx={p.x} cy={p.y} r={4} fill="#1C1917" />)}
      {(doc.annotations ?? []).map((a) => <text key={a.id} x={a.x} y={a.y} textAnchor="middle" fontSize={14} fontStyle="italic" fill="#B42318">{a.text}</text>)}
    </svg>
  )
}
