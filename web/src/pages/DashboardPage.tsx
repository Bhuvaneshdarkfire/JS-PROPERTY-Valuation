import { keepPreviousData, useQuery } from '@tanstack/react-query'
import { AlertTriangle, CheckCircle2, ClipboardCheck, Folder, Hourglass, UserCheck as AssignmentIcon } from 'lucide-react'
import { useState } from 'react'
import { Link } from 'react-router'
import { api, errorMessage } from '../lib/api'
import { useCompanyOptions } from '../lib/finance'
import { fmtDateTime, STATUS_LABEL } from '../lib/format'
import type { CaseListItem, CaseStatus, Paginated } from '../lib/types'
import { Card, EmptyState, ErrorBox, Loading, Select, StatusBadge, cx } from '../components/ui'
import { REVIEW_STATUSES } from '../components/Layout'
import { CaseTypeModal } from './CaseTypesPage'
import { CompanyModal } from './FinanceCompaniesPage'
import { useCaseTypes } from '../lib/caseTypes'
import { CaseTypeBadge } from '../components/CaseTypeBadge'
import { Landmark, Plus, Tags } from 'lucide-react'

interface Summary {
  totals: { total: number; unassigned: number; assigned: number; inProgress: number; pendingReview: number; underReview: number; correctionsRequired: number; approved: number; approvedThisMonth: number }
  byStatus: Record<CaseStatus, number>
  engineerWorkload: { engineerId: string; name: string; active: number; inReview: number; byCompany?: { financeCompanyId: string | null; name: string; active: number }[] }[]
  byFinanceCompany?: { financeCompanyId: string | null; name: string; ticketPrefix: string | null; total: number; open: number; approved: number }[]
  daily: { date: string; created: number; approved: number }[]
  byCaseType?: { caseTypeId: string | null; name: string; color: string | null; total: number; open: number; approved: number }[]
}

const KPI_TONE = {
  ink: 'text-navy',
  primary: 'text-primary',
  ochre: 'text-ochre-dark',
  success: 'text-success',
  error: 'text-danger',
}

function Kpi({ label, hint, value, to, icon: Icon, tone }: { label: string; hint: string; value: number; to: string; icon: typeof Folder; tone: keyof typeof KPI_TONE }) {
  return (
    <Link to={to} className="flex flex-col justify-between gap-2 rounded-[8px] border border-line bg-white p-4 transition-colors duration-150 hover:border-primary/50">
      <div className="flex items-center justify-between gap-2">
        <span className="text-xs font-medium text-muted">{label}</span>
        <span className={cx('flex h-7 w-7 shrink-0 items-center justify-center rounded-[4px] bg-surface-low', KPI_TONE[tone])}><Icon size={16} aria-hidden="true" /></span>
      </div>
      <span className={cx('font-mono text-2xl font-semibold tracking-tight', tone === 'ink' || tone === 'primary' ? 'text-navy' : KPI_TONE[tone])}>{value}</span>
      <span className="text-xs font-semibold text-muted">{hint}</span>
    </Link>
  )
}

/** "2d 6h" style age, from a real timestamp. */
function age(iso: string) {
  const h = Math.max(0, Math.floor((Date.now() - new Date(iso).getTime()) / 3_600_000))
  return h >= 24 ? `${Math.floor(h / 24)}d ${h % 24}h` : `${h}h`
}

/** 30-day grouped bar chart drawn from the API's daily counts. */
function ActivityChart({ daily }: { daily: Summary['daily'] }) {
  const max = Math.max(4, ...daily.map((d) => Math.max(d.created, d.approved)))
  const top = Math.ceil(max / 4) * 4
  const W = 640, H = 200, L = 36, B = 170, T = 16
  const step = (W - L - 10) / Math.max(1, daily.length)
  const bw = Math.max(2, step / 2 - 1.5)
  const y = (v: number) => B - ((B - T) * v) / top
  const label = (d: string) => new Date(`${d}T00:00:00`).toLocaleDateString('en-IN', { day: '2-digit', month: 'short' })
  return (
    <svg viewBox={`0 0 ${W} ${H}`} className="h-52 w-full" role="img" aria-label="Cases created and approved per day over the last 30 days">
      {[0, 1, 2, 3, 4].map((i) => {
        const v = (top / 4) * i
        return (
          <g key={i}>
            <line x1={L} x2={W - 6} y1={y(v)} y2={y(v)} stroke={i ? '#E4DFD5' : '#A8A097'} strokeDasharray={i ? '4 4' : undefined} />
            <text x={L - 8} y={y(v) + 4} textAnchor="end" fontSize="11" fill="#57534E">{v}</text>
          </g>
        )
      })}
      {daily.map((d, i) => {
        const x = L + 4 + i * step
        return (
          <g key={d.date}>
            <title>{`${label(d.date)}: ${d.created} created, ${d.approved} approved`}</title>
            <rect x={x} y={y(d.created)} width={bw} height={B - y(d.created)} rx="2" fill="#B84A27" />
            <rect x={x + bw + 1} y={y(d.approved)} width={bw} height={B - y(d.approved)} rx="2" fill="#1C1917" />
            {(i % 7 === 0 || (i === daily.length - 1 && i % 7 > 3)) && <text x={x + bw} y={H - 8} textAnchor="middle" fontSize="11" fill="#57534E">{label(d.date)}</text>}
          </g>
        )
      })}
    </svg>
  )
}

export function DashboardPage() {
  const [company, setCompany] = useState('')
  const [creating, setCreating] = useState<'type' | 'company' | null>(null)
  const caseTypes = useCaseTypes()
  const companies = useCompanyOptions()
  const params = company ? { financeCompanyId: company } : {}
  const q = useQuery({ queryKey: ['dashboard', company], queryFn: () => api.get<Summary>('/dashboard/summary', params), refetchInterval: 60_000, placeholderData: keepPreviousData })
  const pending = useQuery({ queryKey: ['cases', 'pending-review', company], queryFn: () => api.get<Paginated<CaseListItem>>('/cases', { status: REVIEW_STATUSES, limit: 4, sort: 'updatedAt', order: 'asc', ...params }) })
  const recent = useQuery({ queryKey: ['cases', 'recent', company], queryFn: () => api.get<Paginated<CaseListItem>>('/cases', { limit: 6, sort: 'updatedAt', order: 'desc', ...params }) })
  if (q.isPending) return <Loading />
  if (q.isError) return <ErrorBox error={errorMessage(q.error)} onRetry={() => q.refetch()} />
  const { totals: t, byStatus, engineerWorkload, daily, byFinanceCompany = [], byCaseType = [] } = q.data
  const maxType = Math.max(1, ...byCaseType.map((x) => x.total))
  const cq = company ? `&financeCompanyId=${company}` : ''
  const total = Math.max(1, t.total)
  const dist: { label: string; value: number; color: string; to: string }[] = [
    { label: 'Approved', value: byStatus.APPROVED ?? 0, color: 'bg-success', to: 'APPROVED' },
    { label: 'Assigned & in progress', value: (byStatus.ASSIGNED ?? 0) + (byStatus.IN_PROGRESS ?? 0), color: 'bg-espresso', to: 'ASSIGNED,IN_PROGRESS' },
    { label: 'Submitted / under review', value: (byStatus.SUBMITTED ?? 0) + (byStatus.RESUBMITTED ?? 0) + (byStatus.UNDER_REVIEW ?? 0), color: 'bg-ochre', to: REVIEW_STATUSES },
    { label: 'Correction required', value: byStatus.CORRECTION_REQUIRED ?? 0, color: 'bg-primary', to: 'CORRECTION_REQUIRED' },
    { label: 'Unassigned', value: byStatus.NEW ?? 0, color: 'bg-slate-400', to: 'NEW' },
    { label: 'Rejected / cancelled', value: (byStatus.REJECTED ?? 0) + (byStatus.CANCELLED ?? 0), color: 'bg-danger', to: 'REJECTED,CANCELLED' },
  ]
  const now = new Date().toLocaleString('en-IN', { weekday: 'long', day: '2-digit', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit', timeZone: 'Asia/Kolkata' })
  const maxCompany = Math.max(1, ...byFinanceCompany.map((c) => c.total))

  return (
    <div className="flex flex-col gap-6">
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 className="font-display text-[22px] font-bold leading-7 tracking-tight text-navy">Operations Overview</h1>
          <p className="text-[13px] text-muted">{now} IST · {t.total} cases</p>
        </div>
        <div className="w-full sm:w-72"><Select label="Finance company" value={company} onChange={(e) => setCompany(e.target.value)} placeholder="All companies" options={[...(companies.data ?? []).map((c) => ({ value: c.id, label: c.name })), { value: 'none', label: 'No finance company' }]} /></div>
      </div>

      <section aria-label="Key figures" className="grid grid-cols-2 gap-4 md:grid-cols-3 xl:grid-cols-6">
        <Kpi label="Total Cases" hint="Active & archived" value={t.total} to={`/cases?${cq.slice(1)}`} icon={Folder} tone="ink" />
        <Kpi label="Assigned" hint="Awaiting site visit" value={t.assigned} to={`/cases?status=ASSIGNED${cq}`} icon={AssignmentIcon} tone="primary" />
        <Kpi label="In Progress" hint="Field data ongoing" value={t.inProgress} to={`/cases?status=IN_PROGRESS${cq}`} icon={Hourglass} tone="ink" />
        <Kpi label="Pending Review" hint="Submitted for QA" value={t.pendingReview + t.underReview} to="/review" icon={ClipboardCheck} tone="ochre" />
        <Kpi label="Approved" hint={`${t.approvedThisMonth} this month`} value={t.approved} to={`/cases?status=APPROVED${cq}`} icon={CheckCircle2} tone="success" />
        <Kpi label="Corrections" hint="Returned to field" value={t.correctionsRequired} to={`/cases?status=CORRECTION_REQUIRED${cq}`} icon={AlertTriangle} tone="error" />
      </section>

      <section className="grid grid-cols-1 gap-6 lg:grid-cols-3">
        <Card title="Case Setup" actions={<Link to="/case-types" className="text-sm font-semibold text-primary">Manage</Link>}>
          <p className="-mt-1 mb-4 text-sm text-muted">Case types and finance companies appear in the case form and in the engineer app.</p>
          <div className="mb-4 flex flex-wrap gap-2">
            {(caseTypes.data ?? []).filter((x) => x.isActive).map((x) => <CaseTypeBadge key={x.id} t={x} />)}
            {caseTypes.data?.length === 0 && <span className="text-sm text-muted">No case types yet.</span>}
          </div>
          <div className="grid gap-2 sm:grid-cols-2 lg:grid-cols-1 2xl:grid-cols-2">
            <button type="button" onClick={() => setCreating('type')} className="flex min-h-11 items-center gap-2 whitespace-nowrap rounded-[6px] border border-line bg-surface-low px-3 text-sm font-semibold text-navy hover:bg-surface-container">
              <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-[4px] bg-primary-container text-primary"><Tags size={16} aria-hidden="true" /></span>
              <Plus size={14} aria-hidden="true" />Case type
            </button>
            <button type="button" onClick={() => setCreating('company')} className="flex min-h-11 items-center gap-2 whitespace-nowrap rounded-[6px] border border-line bg-surface-low px-3 text-sm font-semibold text-navy hover:bg-surface-container">
              <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-[4px] bg-ochre-container text-ochre-dark"><Landmark size={16} aria-hidden="true" /></span>
              <Plus size={14} aria-hidden="true" />Finance company
            </button>
          </div>
        </Card>
        <Card className="lg:col-span-2" title="Cases by Type" actions={<Link to="/cases" className="text-sm font-semibold text-primary">View cases</Link>}>
          {byCaseType.length === 0 ? <p className="text-sm text-muted">No case types yet. Create one in Case Setup.</p> : (
            <ul className="flex flex-col gap-3">
              {byCaseType.map((x) => (
                <li key={x.caseTypeId ?? 'none'} className="grid grid-cols-[minmax(0,11rem)_1fr_auto] items-center gap-3 text-sm">
                  <Link to={`/cases?caseTypeId=${x.caseTypeId ?? 'none'}${cq}`} className="truncate font-medium hover:text-primary">{x.name}</Link>
                  <div className="h-3 overflow-hidden rounded-full bg-surface-container" title={`${x.open} open, ${x.approved} approved`}>
                    <div className="h-full rounded-full" style={{ width: `${(x.total / maxType) * 100}%`, backgroundColor: x.color ?? '#A8A097' }} />
                  </div>
                  <span className="text-right font-mono text-xs text-muted">{x.total} total · {x.open} open · {x.approved} approved</span>
                </li>
              ))}
            </ul>
          )}
        </Card>
      </section>

      <section className="grid grid-cols-1 gap-6 lg:grid-cols-3">
        <Card className="lg:col-span-2" title="Case Activity (Last 30 Days)" actions={
          <div className="flex items-center gap-4 text-xs">
            <span className="inline-flex items-center gap-1.5"><span className="h-2.5 w-2.5 rounded-sm bg-primary" />Created</span>
            <span className="inline-flex items-center gap-1.5"><span className="h-2.5 w-2.5 rounded-sm bg-espresso" />Approved</span>
          </div>
        }>
          <ActivityChart daily={daily} />
        </Card>
        <Card title="Status Distribution">
          <p className="-mt-1 mb-3 font-mono text-xs text-muted">{t.total} total cases</p>
          <div className="mb-4 flex h-3 w-full overflow-hidden rounded-[4px] bg-surface-container" aria-hidden="true">
            {dist.map((d) => <span key={d.label} className={d.color} style={{ width: `${(d.value / total) * 100}%` }} />)}
          </div>
          <ul className="flex flex-col gap-3">
            {dist.map((d) => (
              <li key={d.label}>
                <Link to={`/cases?status=${d.to}${cq}`} className="flex flex-col gap-1 hover:opacity-80">
                  <span className="flex justify-between text-xs"><span className="text-navy">{d.label}</span><span className="text-muted tabular">{d.value} ({Math.round((d.value / total) * 100)}%)</span></span>
                  <span className="flex items-center gap-2"><span className={cx('h-2.5 w-2.5 shrink-0 rounded-[3px]', d.color)} /><span className="h-1.5 w-full rounded-full bg-surface-low"><span className={cx('block h-full rounded-full', d.color)} style={{ width: `${(d.value / total) * 100}%` }} /></span></span>
                </Link>
              </li>
            ))}
          </ul>
        </Card>
      </section>

      <section className="grid grid-cols-1 gap-6 lg:grid-cols-2">
        <Card title="Engineer Workload" actions={<Link to="/engineers" className="text-sm font-semibold text-primary">View all</Link>}>
          {engineerWorkload.length === 0 ? <p className="text-sm text-muted">No active engineers.</p> : (
            <div className="overflow-x-auto">
              <table className="w-full text-left text-sm">
                <thead><tr className="border-b border-line text-xs text-muted"><th className="py-2 pr-3 font-medium">Engineer</th><th className="px-2 py-2 text-right font-medium">Active</th><th className="px-2 py-2 text-right font-medium">In review</th><th className="py-2 pl-2 font-medium">By company</th></tr></thead>
                <tbody className="divide-y divide-line">
                  {engineerWorkload.slice(0, 8).map((e) => (
                    <tr key={e.engineerId}>
                      <td className="py-2.5 pr-3 font-medium"><Link to={`/cases?assignedToId=${e.engineerId}`} className="hover:text-primary">{e.name}</Link></td>
                      <td className="px-2 py-2.5 text-right font-mono text-primary">{e.active}</td>
                      <td className="px-2 py-2.5 text-right tabular">{e.inReview}</td>
                      <td className="py-2.5 pl-2 text-xs text-muted">{e.byCompany?.length ? e.byCompany.map((b) => `${b.financeCompanyId ? b.name : 'No company'}: ${b.active}`).join(' · ') : '—'}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </Card>
        <Card title="Pending Review" actions={<Link to="/review" className="text-sm font-semibold text-primary">Open queue ({t.pendingReview + t.underReview})</Link>}>
          {pending.isPending ? <Loading /> : !pending.data?.data.length ? <p className="text-sm text-muted">Nothing waiting for review.</p> : (
            <ul className="flex flex-col divide-y divide-line">
              {pending.data.data.map((c) => (
                <li key={c.id} className="flex items-center justify-between gap-3 py-3">
                  <div className="min-w-0">
                    <p className="truncate text-sm"><span className="font-mono text-[13px] text-navy">{c.referenceNo}</span> · <span className="text-muted">{c.property?.ownerName ?? c.applicantName ?? c.title}</span></p>
                    <p className="truncate text-xs text-muted">{c.assignedTo?.fullName ?? 'Unassigned'} · {STATUS_LABEL[c.status]} {fmtDateTime(c.updatedAt)}</p>
                  </div>
                  <div className="flex shrink-0 items-center gap-2">
                    <span title="Time since last update" className={cx('rounded-[6px] px-2 py-0.5 font-mono text-xs', Date.now() - new Date(c.updatedAt).getTime() > 86_400_000 ? 'bg-error-container text-on-error-container' : 'bg-ochre-container text-on-ochre-container')}>{age(c.updatedAt)}</span>
                    <Link to={`/review?case=${c.id}`} className="text-xs font-semibold text-primary hover:underline">Review →</Link>
                  </div>
                </li>
              ))}
            </ul>
          )}
        </Card>
      </section>

      {byFinanceCompany.length > 0 && (
        <Card title="Cases by Finance Company">
          <ul className="flex flex-col gap-3" role="img" aria-label="Cases per finance company">
            {byFinanceCompany.map((c) => (
              <li key={c.financeCompanyId ?? 'none'} className="grid grid-cols-[minmax(0,12rem)_1fr_auto] items-center gap-3 text-sm">
                <Link to={`/cases?financeCompanyId=${c.financeCompanyId ?? 'none'}`} className="truncate font-medium hover:text-primary">{c.financeCompanyId ? c.name : 'No finance company'}{c.ticketPrefix ? ` (${c.ticketPrefix})` : ''}</Link>
                <div className="flex h-3 overflow-hidden rounded-full bg-surface-container">
                  <div className="bg-primary" style={{ width: `${(c.open / maxCompany) * 100}%` }} />
                  <div className="bg-success" style={{ width: `${(c.approved / maxCompany) * 100}%` }} />
                </div>
                <span className="text-right font-mono text-xs text-muted">{c.total} total · {c.open} open · {c.approved} approved</span>
              </li>
            ))}
          </ul>
        </Card>
      )}

      <Card title="Recent Cases" padded={false} actions={<Link to="/cases" className="text-sm font-semibold text-primary">View all cases</Link>}>
        {recent.isPending ? <Loading /> : !recent.data?.data.length ? <EmptyState title="No cases yet" /> : (
          <div className="overflow-x-auto">
            <table className="w-full text-left text-sm">
              <thead><tr className="border-b border-line bg-surface-low text-xs uppercase tracking-wide text-navy"><th className="px-5 py-2.5 font-semibold">Case ID</th><th className="px-4 py-2.5 font-medium">Property &amp; Owner</th><th className="px-4 py-2.5 font-medium">Location</th><th className="px-4 py-2.5 font-medium">Engineer</th><th className="px-4 py-2.5 font-medium">Status</th><th className="px-4 py-2.5 font-medium">Last Updated</th><th className="px-5 py-2.5 text-right font-medium">Action</th></tr></thead>
              <tbody className="divide-y divide-line">
                {recent.data.data.map((c) => (
                  <tr key={c.id} className="hover:bg-surface-low">
                    <td className="whitespace-nowrap px-5 py-3 font-mono text-[13px] text-primary">{c.referenceNo}</td>
                    <td className="px-4 py-3">{c.title}{c.property?.ownerName ? <span className="text-muted"> ({c.property.ownerName})</span> : null}</td>
                    <td className="px-4 py-3 text-muted">{[c.property?.locality, c.property?.city].filter(Boolean).join(', ') || '—'}</td>
                    <td className="whitespace-nowrap px-4 py-3">{c.assignedTo?.fullName ?? <span className="inline-flex rounded-full border border-dashed border-muted/50 px-2 py-0.5 text-xs text-muted">Unassigned</span>}</td>
                    <td className="px-4 py-3"><StatusBadge status={c.status} /></td>
                    <td className="whitespace-nowrap px-4 py-3 text-xs text-muted tabular">{fmtDateTime(c.updatedAt)}</td>
                    <td className="whitespace-nowrap px-5 py-3 text-right"><Link to={`/cases/${c.id}`} className="text-xs font-semibold text-primary hover:underline">View</Link></td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Card>
      {creating === 'type' && <CaseTypeModal type={null} onClose={() => setCreating(null)} />}
      {creating === 'company' && <CompanyModal company={null} onClose={() => setCreating(null)} />}
    </div>
  )
}
