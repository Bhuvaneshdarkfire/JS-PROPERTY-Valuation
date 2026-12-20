import type { CaseTypeBrief } from '../lib/types'

/** Small tinted pill in the case type's own colour. */
export function CaseTypeBadge({ t }: { t?: Pick<CaseTypeBrief, 'name' | 'color'> | null }) {
  if (!t) return null
  return (
    <span className="inline-flex items-center gap-1.5 whitespace-nowrap rounded-full border px-2 py-0.5 text-xs font-semibold" style={{ borderColor: `${t.color}55`, backgroundColor: `${t.color}1A`, color: t.color }}>
      <span aria-hidden="true" className="h-1.5 w-1.5 rounded-full" style={{ backgroundColor: t.color }} />
      {t.name}
    </span>
  )
}
