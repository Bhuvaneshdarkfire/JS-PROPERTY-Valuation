import { useMutation, useQuery } from '@tanstack/react-query'
import { AlertTriangle, Info, Link2, Search, Sparkles } from 'lucide-react'
import { useState } from 'react'
import { api, errorMessage } from '../lib/api'
import type { CaseListItem, Engineer, Paginated } from '../lib/types'
import { Button, Drawer, ErrorBox, Loading, Textarea, cx, toast } from './ui'

interface Eligible { id: string; activeCases: number; activeCasesForCompany: number; recommended: boolean; isActive: boolean }
type AssignableCase = Pick<CaseListItem, 'id' | 'referenceNo' | 'title' | 'status' | 'assignedTo' | 'financeCompany'>

/**
 * Assign or reassign a case. For finance-company cases the server only accepts engineers linked to
 * that company; other engineers can be linked in the same step ("Link & assign", audited).
 */
export function AssignDrawer({ c, onClose, onDone }: { c: AssignableCase; onClose: () => void; onDone: () => void }) {
  const [engineerId, setEngineerId] = useState(c.assignedTo?.id ?? '')
  const [comment, setComment] = useState('')
  const [filter, setFilter] = useState('')
  const company = c.financeCompany ?? null
  const engineers = useQuery({
    queryKey: ['engineers', 'assign-list'],
    queryFn: () => api.get<Paginated<Engineer>>('/engineers', { isActive: true, limit: 100, order: 'asc' }),
    select: (r) => r.data,
  })
  const eligible = useQuery({
    queryKey: ['eligible-engineers', company?.id],
    queryFn: () => api.get<{ engineers: Eligible[]; recommendedId: string | null }>(`/finance-companies/${company!.id}/eligible-engineers`),
    enabled: !!company,
  })
  const linkedBy = new Map((eligible.data?.engineers ?? []).map((e) => [e.id, e]))
  const needsLink = !!company && !!engineerId && !linkedBy.has(engineerId)
  const m = useMutation({
    mutationFn: () => api.post(`/cases/${c.id}/assign`, { engineerId, comment: comment.trim() || undefined, ...(needsLink ? { linkEngineer: true } : {}) }),
    onSuccess: () => { toast(needsLink ? `Engineer linked to ${company!.name}, assigned and notified` : 'Engineer assigned and notified'); onDone(); onClose() },
  })

  const reassign = !!c.assignedTo
  const q = filter.trim().toLowerCase()
  const all = (engineers.data ?? [])
    .filter((e) => !q || `${e.fullName} ${e.engineerProfile?.region ?? ''} ${e.engineerProfile?.employeeCode ?? ''}`.toLowerCase().includes(q))
    .sort((a, b) => (a.workload?.active ?? 0) - (b.workload?.active ?? 0) || a.fullName.localeCompare(b.fullName))
  const linked = company ? all.filter((e) => linkedBy.has(e.id)).sort((a, b) => Number(linkedBy.get(b.id)!.recommended) - Number(linkedBy.get(a.id)!.recommended)) : all
  const others = company ? all.filter((e) => !linkedBy.has(e.id)) : []
  const loading = engineers.isPending || (!!company && eligible.isPending)
  const loadError = engineers.error ?? eligible.error
  const selected = all.find((e) => e.id === engineerId)

  const row = (e: Engineer, isLinked: boolean) => {
    const current = e.id === c.assignedTo?.id
    const el = linkedBy.get(e.id)
    const w = e.workload
    return (
      <label key={e.id} className={cx('flex cursor-pointer items-center gap-3 rounded-[6px] border p-3 transition-colors', engineerId === e.id ? 'border-primary bg-primary-container/40 ring-1 ring-primary' : 'border-line bg-white hover:bg-surface-low')}>
        <input type="radio" name="engineer" value={e.id} checked={engineerId === e.id} onChange={() => setEngineerId(e.id)} className="h-4 w-4 shrink-0 accent-primary" />
        <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-surface-container text-xs font-semibold text-navy">{e.fullName.split(/\s+/).slice(0, 2).map((p) => p[0]).join('').toUpperCase()}</span>
        <span className="min-w-0 flex-1">
          <span className="flex flex-wrap items-center gap-1.5 text-sm font-semibold text-navy">
            <span className="truncate">{e.fullName}</span>
            {current && <span className="rounded-[4px] bg-surface-container px-2 text-[11px] font-medium text-muted">Current</span>}
            {el?.recommended && <span className="inline-flex items-center gap-1 rounded-[4px] bg-ochre-container px-2 text-[11px] font-semibold text-on-ochre-container"><Sparkles size={11} aria-hidden="true" />Recommended</span>}
            {company && !isLinked && <span className="rounded-[4px] bg-neutral-container px-2 text-[11px] font-semibold text-on-neutral-container">Not linked</span>}
            {company && isLinked && <span className="rounded-[4px] bg-success-container px-2 text-[11px] font-semibold text-on-success-container">Linked to {company.ticketPrefix}</span>}
          </span>
          <span className="block truncate text-xs text-muted">{[e.engineerProfile?.employeeCode, e.engineerProfile?.region].filter(Boolean).join(' · ') || e.email}</span>
        </span>
        <span className="shrink-0 text-right text-xs tabular">
          <span className="block font-mono font-semibold text-navy">{w?.active ?? el?.activeCases ?? 0} active</span>
          <span className="text-muted">{el ? `${el.activeCasesForCompany} for ${company!.ticketPrefix}` : `${w?.inReview ?? 0} in review`}</span>
        </span>
      </label>
    )
  }

  return (
    <Drawer open title={reassign ? 'Reassign case' : 'Assign case'} subtitle={<><span className="font-mono">{c.referenceNo}</span> · {c.title}{company ? ` · ${company.name}` : ''}</>} onClose={onClose}
      footer={
        <>
          <Button variant="secondary" onClick={onClose}>Cancel</Button>
          <Button variant={needsLink ? 'primary' : 'dark'} loading={m.isPending} disabled={!engineerId || engineerId === c.assignedTo?.id} onClick={() => m.mutate()}>
            {needsLink ? <><Link2 size={16} aria-hidden="true" />Link &amp; assign</> : reassign ? 'Confirm reassignment' : 'Assign engineer'}
          </Button>
        </>
      }>
      <div className="flex flex-col gap-4">
        {m.isError && <ErrorBox error={errorMessage(m.error)} />}
        {reassign && (
          <div className="flex gap-3 rounded-[6px] border-l-4 border-ochre bg-ochre-container p-3 text-sm text-on-warning-container">
            <AlertTriangle size={18} className="mt-0.5 shrink-0" aria-hidden="true" />
            <p>Currently assigned to <strong>{c.assignedTo!.fullName}</strong>. Reassigning removes their access immediately{c.status === 'IN_PROGRESS' ? '; unsynced work on their device will be rejected' : ''}.</p>
          </div>
        )}
        {company && (
          <div className="flex gap-3 rounded-[6px] border-l-4 border-primary bg-primary-container/60 p-3 text-sm text-on-primary-container">
            <Info size={18} className="mt-0.5 shrink-0" aria-hidden="true" />
            <p>{company.name} cases go to engineers linked to this company. You can link another engineer here; they will then also be eligible for future {company.name} cases.</p>
          </div>
        )}
        <div className="relative flex items-center">
          <Search size={18} className="pointer-events-none absolute left-3 text-muted" aria-hidden="true" />
          <input type="search" aria-label="Filter engineers" placeholder="Filter by name, region or code" value={filter} onChange={(e) => setFilter(e.target.value)}
            className="min-h-11 w-full rounded-[6px] border border-line pl-9 pr-3 text-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary/20" />
        </div>
        {loading ? <Loading /> : loadError ? <ErrorBox error={errorMessage(loadError)} onRetry={() => { engineers.refetch(); eligible.refetch() }} /> : (
          <>
            <fieldset className="flex flex-col gap-2">
              <legend className="mb-1 text-xs font-semibold tracking-wide text-muted">{company ? `LINKED TO ${company.name.toUpperCase()} (${linked.length})` : `ACTIVE ENGINEERS (${linked.length})`}</legend>
              {linked.length ? linked.map((e) => row(e, true)) : (
                <p className="rounded-[6px] border border-dashed border-line p-3 text-sm text-muted">{company ? `No engineers are linked to ${company.name} yet. Choose one below to link and assign.` : 'No active engineers match.'}</p>
              )}
            </fieldset>
            {company && others.length > 0 && (
              <fieldset className="flex flex-col gap-2">
                <legend className="mb-1 text-xs font-semibold tracking-wide text-muted">OTHER ENGINEERS ({others.length})</legend>
                {others.map((e) => row(e, false))}
              </fieldset>
            )}
          </>
        )}
        {needsLink && selected && (
          <p role="status" className="flex gap-2 rounded-[6px] bg-warning-container p-3 text-sm text-on-warning-container">
            <Link2 size={16} className="mt-0.5 shrink-0" aria-hidden="true" />
            {selected.fullName} will be linked to {company!.name} and assigned this case. The link is recorded in the audit log.
          </p>
        )}
        <Textarea label="Note to engineer (optional)" maxLength={1000} value={comment} onChange={(e) => setComment(e.target.value)} />
      </div>
    </Drawer>
  )
}
