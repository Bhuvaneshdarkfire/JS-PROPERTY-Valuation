import { keepPreviousData, useQuery, useQueryClient } from '@tanstack/react-query'
import { Plus, Search, SlidersHorizontal, UserPlus } from 'lucide-react'
import { useEffect, useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router'
import { api, errorMessage } from '../lib/api'
import { ALL_STATUSES, fmtDate, humanize, STATUS_LABEL } from '../lib/format'
import type { CaseListItem, CaseStatus, Engineer, Paginated } from '../lib/types'
import { Badge, Card, EmptyState, ErrorBox, Input, Loading, Pagination, Select, StatusBadge, cx } from '../components/ui'
import { AssignDrawer } from '../components/AssignDrawer'
import { useConfig } from '../lib/config'
import { useCaseTypes } from '../lib/caseTypes'
import { CaseTypeBadge } from '../components/CaseTypeBadge'
import { PageHeader } from '../components/Layout'
import { useCompanyOptions } from '../lib/finance'

export function useEngineerOptions() {
  return useQuery({
    queryKey: ['engineers', 'options'],
    queryFn: () => api.get<Paginated<Engineer>>('/engineers', { isActive: true, limit: 100, order: 'asc' }),
    select: (r) => r.data.map((e) => ({ value: e.id, label: `${e.fullName}${e.engineerProfile?.region ? ` (${e.engineerProfile.region})` : ''}` })),
    staleTime: 60_000,
  })
}

export function CasesPage() {
  const [params, setParams] = useSearchParams()
  const nav = useNavigate()
  const engineers = useEngineerOptions()
  const companies = useCompanyOptions()
  const [search, setSearch] = useState(params.get('search') ?? '')
  const [assigning, setAssigning] = useState<CaseListItem | null>(null)
  const [moreOpen, setMoreOpen] = useState(() => ['propertyType', 'location', 'priority', 'assignedFrom', 'assignedTo'].some((k) => params.get(k)))
  const qc = useQueryClient()
  const config = useConfig()
  const caseTypes = useCaseTypes()

  const filters = {
    status: params.get('status') ?? '',
    assignedToId: params.get('assignedToId') ?? '',
    location: params.get('location') ?? '',
    priority: params.get('priority') ?? '',
    financeCompanyId: params.get('financeCompanyId') ?? '',
    propertyType: params.get('propertyType') ?? '',
    caseTypeId: params.get('caseTypeId') ?? '',
    assignedFrom: params.get('assignedFrom') ?? '',
    assignedTo: params.get('assignedTo') ?? '',
    sort: params.get('sort') ?? 'updatedAt',
    page: Number(params.get('page') ?? 1),
    search: params.get('search') ?? '',
  }
  const set = (patch: Partial<Record<keyof typeof filters, string | number>>) => {
    const next = new URLSearchParams(params)
    for (const [k, v] of Object.entries(patch)) {
      if (v === '' || v === undefined || (k === 'page' && v === 1)) next.delete(k)
      else next.set(k, String(v))
    }
    if (!('page' in patch)) next.delete('page')
    setParams(next, { replace: true })
  }

  // Header search navigates here with ?search=; mirror it into the box.
  useEffect(() => setSearch(params.get('search') ?? ''), [params])

  // Debounced free-text search.
  useEffect(() => {
    const t = setTimeout(() => { if (search !== filters.search) set({ search }) }, 350)
    return () => clearTimeout(t)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [search])

  const q = useQuery({
    queryKey: ['cases', filters],
    queryFn: () =>
      api.get<Paginated<CaseListItem>>('/cases', {
        page: filters.page, limit: 20, sort: filters.sort, order: filters.sort === 'referenceNo' ? 'asc' : 'desc',
        status: filters.status || undefined, assignedToId: filters.assignedToId || undefined, location: filters.location || undefined,
        priority: filters.priority || undefined, financeCompanyId: filters.financeCompanyId || undefined, search: filters.search || undefined,
        assignedFrom: filters.assignedFrom || undefined, assignedTo: filters.assignedTo || undefined, propertyType: filters.propertyType || undefined, caseTypeId: filters.caseTypeId || undefined,
      }),
    placeholderData: keepPreviousData,
  })

  // Chip counts come from the dashboard summary (same organisation scope, optional company filter).
  const counts = useQuery({
    queryKey: ['dashboard', filters.financeCompanyId],
    queryFn: () => api.get<{ byStatus: Record<CaseStatus, number>; totals: { total: number } }>('/dashboard/summary', filters.financeCompanyId ? { financeCompanyId: filters.financeCompanyId } : {}),
    staleTime: 30_000,
  })
  const chips: { value: string; label: string }[] = [{ value: '', label: 'All' }, ...ALL_STATUSES.map((st) => ({ value: st, label: STATUS_LABEL[st] }))]
  const chipCount = (v: string) => (v === '' ? counts.data?.totals.total : v.split(',').reduce((n, st) => n + (counts.data?.byStatus[st as CaseStatus] ?? 0), 0))

  const statusOptions = [
    ...ALL_STATUSES.map((s) => ({ value: s, label: STATUS_LABEL[s] })),
    { value: 'SUBMITTED,RESUBMITTED', label: 'Awaiting review' },
    { value: 'ASSIGNED,IN_PROGRESS', label: 'Assigned / in progress' },
  ]
  if (filters.status && !statusOptions.some((o) => o.value === filters.status)) statusOptions.push({ value: filters.status, label: filters.status.split(',').map((s) => STATUS_LABEL[s as CaseStatus] ?? s).join(', ') })
  const active = Object.entries(filters).filter(([k, v]) => !['page', 'sort'].includes(k) && v).length
  const advancedActive = (['status', 'propertyType', 'location', 'priority', 'assignedFrom', 'assignedTo'] as const).filter((k) => filters[k]).length + (filters.sort !== 'updatedAt' ? 1 : 0)

  return (
    <>
      <PageHeader title="Case Management" subtitle="Create, assign and review property valuation cases" actions={<Link to="/cases/new" className="inline-flex min-h-10 items-center gap-1.5 rounded-[6px] bg-primary px-4 text-sm font-semibold text-white hover:bg-primary-dark"><Plus size={18} aria-hidden="true" />New case</Link>} />
      <div role="group" aria-label="Filter by status" className="mb-4 flex gap-2 overflow-x-auto pb-1 lg:flex-wrap lg:overflow-visible">
        {chips.map((ch) => {
          const on = filters.status === ch.value
          const n = chipCount(ch.value)
          return (
            <button key={ch.value || 'all'} type="button" aria-pressed={on} onClick={() => set({ status: ch.value })}
              className={cx('inline-flex min-h-9 shrink-0 items-center gap-2 rounded-[6px] border px-3 text-[13px] font-semibold transition-colors duration-150', on ? 'border-espresso bg-espresso text-white' : 'border-line bg-white text-navy hover:bg-surface-low')}>
              {ch.label}
              {n !== undefined && <span className={cx('font-mono text-xs', on ? 'text-on-espresso/80' : 'text-muted')}>{n}</span>}
            </button>
          )
        })}
      </div>
      <Card padded={false}>
        <div className="flex flex-col gap-3 border-b border-line bg-white p-4">
          <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-[minmax(0,2fr)_repeat(3,minmax(0,1fr))_auto] lg:items-end">
            <div className="flex flex-col gap-1">
              <label htmlFor="case-search" className="text-xs font-medium tracking-wide text-navy">Search</label>
              <div className="relative flex items-center">
                <Search size={18} className="pointer-events-none absolute left-3 text-muted" aria-hidden="true" />
                <input id="case-search" type="search" placeholder="Reference, title, owner, applicant…" value={search} onChange={(e) => setSearch(e.target.value)}
                  className="min-h-11 w-full rounded-[6px] border border-line bg-white pl-9 pr-3 text-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary/20" />
              </div>
            </div>
            <div className={cx(moreOpen ? 'contents' : 'hidden sm:contents')}>
            <Select label="Case type" value={filters.caseTypeId} onChange={(e) => set({ caseTypeId: e.target.value })} options={[...(caseTypes.data ?? []).map((t) => ({ value: t.id, label: t.name })), { value: 'none', label: 'No case type' }]} placeholder="All case types" />
            <Select label="Engineer" value={filters.assignedToId} onChange={(e) => set({ assignedToId: e.target.value })} options={engineers.data ?? []} placeholder="All engineers" />
            <Select label="Finance company" value={filters.financeCompanyId} onChange={(e) => set({ financeCompanyId: e.target.value })} options={[...(companies.data ?? []).map((c) => ({ value: c.id, label: `${c.name} (${c.ticketPrefix})` })), { value: 'none', label: 'No finance company' }]} placeholder="All companies" />
            </div>
            <button type="button" aria-expanded={moreOpen} aria-controls="more-filters" onClick={() => setMoreOpen((v) => !v)}
              className={cx('inline-flex min-h-11 items-center justify-center gap-2 whitespace-nowrap rounded-[6px] border px-4 text-sm font-semibold transition-colors', moreOpen || advancedActive ? 'border-primary bg-primary-container/50 text-on-primary-container' : 'border-line bg-white text-navy hover:bg-surface-low')}>
              <SlidersHorizontal size={16} aria-hidden="true" /><span className="sm:hidden">Filters</span><span className="hidden sm:inline">More filters</span>{advancedActive > 0 && <span className="rounded-full bg-primary px-1.5 text-xs text-white tabular">{advancedActive}</span>}
            </button>
          </div>
          {moreOpen && (
            <div id="more-filters" className="grid gap-3 rounded-[6px] bg-surface-low p-3 sm:grid-cols-2 lg:grid-cols-4">
              <Select label="Status" value={filters.status} onChange={(e) => set({ status: e.target.value })} options={statusOptions} placeholder="All statuses" />
              <Select label="Property type" value={filters.propertyType} onChange={(e) => set({ propertyType: e.target.value })} options={(config.data?.propertyTypes ?? []).map((t) => ({ value: t, label: humanize(t) }))} placeholder="All property types" />
              <Input label="Location" placeholder="City, locality…" defaultValue={filters.location} onBlur={(e) => set({ location: e.target.value.trim() })} onKeyDown={(e) => e.key === 'Enter' && set({ location: (e.target as HTMLInputElement).value.trim() })} />
              <Select label="Priority" value={filters.priority} onChange={(e) => set({ priority: e.target.value })} options={['LOW', 'NORMAL', 'HIGH', 'URGENT'].map((p) => ({ value: p, label: p[0] + p.slice(1).toLowerCase() }))} placeholder="Any priority" />
              <Input label="Assigned from" type="date" value={filters.assignedFrom} onChange={(e) => set({ assignedFrom: e.target.value })} />
              <Input label="Assigned to" type="date" value={filters.assignedTo} onChange={(e) => set({ assignedTo: e.target.value })} />
              <Select label="Sort by" value={filters.sort} onChange={(e) => set({ sort: e.target.value })} options={[{ value: 'updatedAt', label: 'Last updated' }, { value: 'createdAt', label: 'Created' }, { value: 'assignedAt', label: 'Assigned date' }, { value: 'dueDate', label: 'Due date' }, { value: 'referenceNo', label: 'Reference' }]} />
            </div>
          )}
          {active > 0 && (
            <div className="flex items-center justify-between text-sm">
              <span className="text-muted">{q.data ? `${q.data.meta.total} matching case${q.data.meta.total === 1 ? '' : 's'}` : ''}</span>
              <button className="font-semibold text-primary hover:underline" onClick={() => { setSearch(''); setParams({}, { replace: true }) }}>Clear {active} filter{active > 1 ? 's' : ''}</button>
            </div>
          )}
        </div>
        {q.isPending ? (
          <Loading />
        ) : q.isError ? (
          <div className="p-4"><ErrorBox error={errorMessage(q.error)} onRetry={() => q.refetch()} /></div>
        ) : q.data.data.length === 0 ? (
          <EmptyState title="No cases found" message={active ? 'Try changing or clearing the filters.' : 'Create the first valuation case to get started.'} />
        ) : (
          <div className={cx(q.isFetching && 'opacity-60')}>
            {/* Desktop / tablet table */}
            <div className="hidden overflow-x-auto md:block">
              <table className="w-full text-left text-sm">
                <thead className="border-b border-line bg-surface-low text-xs uppercase tracking-wide text-navy">
                  <tr>
                    <th className="whitespace-nowrap px-4 py-3 font-semibold">Case</th>
                    <th className="whitespace-nowrap px-4 py-3 font-semibold">Property</th>
                    <th className="whitespace-nowrap px-4 py-3 font-semibold">Finance company</th>
                    <th className="whitespace-nowrap px-4 py-3 font-semibold">Engineer</th>
                    <th className="whitespace-nowrap px-4 py-3 font-semibold">Status</th>
                    <th className="whitespace-nowrap px-4 py-3 font-semibold">Dates</th>
                    <th className="px-4 py-3 text-right font-semibold"><span className="sr-only">Actions</span></th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-line">
                  {q.data.data.map((c) => {
                    const overdue = isOverdue(c)
                    return (
                      <tr key={c.id} className="cursor-pointer align-top hover:bg-surface-low" onClick={() => nav(`/cases/${c.id}`)}>
                        <td className="px-4 py-3">
                          <Link to={`/cases/${c.id}`} className="whitespace-nowrap font-mono text-[13px] font-medium text-primary hover:underline" onClick={(e) => e.stopPropagation()}>{c.referenceNo}</Link>
                          <CaseTags c={c} />
                        </td>
                        <td className="max-w-64 px-4 py-3">
                          <p className="truncate font-medium text-navy" title={c.title}>{c.title}</p>
                          <p className="truncate text-xs text-muted">{[c.property?.propertyType ? humanize(c.property.propertyType) : null, [c.property?.locality, c.property?.city].filter(Boolean).join(', ')].filter(Boolean).join(' · ') || '—'}</p>
                        </td>
                        <td className="max-w-48 px-4 py-3">
                          {c.financeCompany ? <p className="truncate font-medium">{c.financeCompany.name}</p> : <p className="text-muted">—</p>}
                          {c.applicantName && <p className="truncate text-xs text-muted">{c.applicantName}{c.financeReference ? ` · ${c.financeReference}` : ''}</p>}
                        </td>
                        <td className="whitespace-nowrap px-4 py-3">{c.assignedTo?.fullName ?? (c.status === 'NEW' ? <span className="text-muted">—</span> : <UnassignedPill />)}</td>
                        <td className="px-4 py-3"><StatusBadge status={c.status} /></td>
                        <td className="whitespace-nowrap px-4 py-3 text-xs tabular">
                          <p><span className="text-muted">Assigned </span>{fmtDate(c.assignedAt)}</p>
                          <p className={cx(overdue && 'font-semibold text-danger')}><span className={overdue ? '' : 'text-muted'}>Due </span>{fmtDate(c.dueDate)}{overdue ? ' · overdue' : ''}</p>
                        </td>
                        <td className="px-4 py-3 text-right">{canAssign(c) && <AssignButton c={c} onClick={() => setAssigning(c)} />}</td>
                      </tr>
                    )
                  })}
                </tbody>
              </table>
            </div>
            {/* Phone cards */}
            <ul className="divide-y divide-line md:hidden">
              {q.data.data.map((c) => {
                const overdue = isOverdue(c)
                return (
                  <li key={c.id} className="flex flex-col gap-2 p-4">
                    <div className="flex items-start justify-between gap-3">
                      <Link to={`/cases/${c.id}`} className="font-mono text-[13px] font-semibold text-navy">{c.referenceNo}</Link>
                      <StatusBadge status={c.status} />
                    </div>
                    <Link to={`/cases/${c.id}`} className="block">
                      <p className="font-medium text-navy">{c.title}</p>
                      <p className="text-xs text-muted">{[c.financeCompany?.name, c.applicantName, [c.property?.locality, c.property?.city].filter(Boolean).join(', ')].filter(Boolean).join(' · ') || '—'}</p>
                    </Link>
                    <CaseTags c={c} />
                    <div className="flex items-center justify-between gap-3 text-xs">
                      <span>{c.assignedTo?.fullName ?? (c.status === 'NEW' ? <span className="text-muted">No engineer yet</span> : <UnassignedPill />)}</span>
                      <span className={cx('tabular', overdue ? 'font-semibold text-danger' : 'text-muted')}>Due {fmtDate(c.dueDate)}</span>
                    </div>
                    {canAssign(c) && <div><AssignButton c={c} onClick={() => setAssigning(c)} /></div>}
                  </li>
                )
              })}
            </ul>
          </div>
        )}
        {q.data && <Pagination page={q.data.meta.page} totalPages={q.data.meta.totalPages} total={q.data.meta.total} onPage={(p) => set({ page: p })} />}
      </Card>
      {assigning && <AssignDrawer c={assigning} onClose={() => setAssigning(null)} onDone={() => { qc.invalidateQueries({ queryKey: ['cases'] }); qc.invalidateQueries({ queryKey: ['dashboard'] }); qc.invalidateQueries({ queryKey: ['engineers'] }) }} />}
    </>
  )
}

const CLOSED = ['APPROVED', 'REJECTED', 'CANCELLED']
const isOverdue = (c: CaseListItem) => !!c.dueDate && new Date(c.dueDate) < new Date() && !CLOSED.includes(c.status)
/** Statuses from which the server allows (re)assignment. */
const canAssign = (c: CaseListItem) => ['NEW', 'ASSIGNED', 'IN_PROGRESS'].includes(c.status)

function UnassignedPill() {
  return <span className="inline-flex items-center rounded-[4px] border border-dashed border-muted/50 px-2 py-0.5 text-xs font-medium text-muted">Unassigned</span>
}

function AssignButton({ c, onClick }: { c: CaseListItem; onClick: () => void }) {
  return (
    <button type="button" onClick={(e) => { e.stopPropagation(); onClick() }}
      className={cx('inline-flex min-h-9 items-center gap-1.5 whitespace-nowrap rounded-[6px] px-3 text-xs font-semibold transition-colors', c.assignedTo ? 'border border-line bg-white text-navy hover:bg-surface-low' : 'bg-espresso text-white hover:bg-espresso-hover')}>
      <UserPlus size={14} aria-hidden="true" />{c.assignedTo ? 'Reassign' : 'Assign'}
    </button>
  )
}

function CaseTags({ c }: { c: CaseListItem }) {
  const comments = c._count?.reviewComments ?? 0
  if (!c.caseType && c.priority !== 'HIGH' && c.priority !== 'URGENT' && !comments) return null
  return (
    <div className="mt-1.5 flex flex-wrap gap-1.5">
      <CaseTypeBadge t={c.caseType} />
      {(c.priority === 'HIGH' || c.priority === 'URGENT') && <Badge tone="red">{c.priority === 'URGENT' ? 'Urgent' : 'High'}</Badge>}
      {comments > 0 && <Badge tone="amber">{comments} comment{comments > 1 ? 's' : ''}</Badge>}
    </div>
  )
}

