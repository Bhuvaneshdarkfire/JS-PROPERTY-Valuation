import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { lazy, Suspense, useState } from 'react'
import { Link, useParams, useSearchParams } from 'react-router'
import { AlertCircle, ArrowLeft, CheckCircle2, Lock, ShieldCheck } from 'lucide-react'
import { api, errorCode, errorMessage } from '../lib/api'
import { fmtBytes, fmtDate, fmtDateTime, fmtMoney, fmtNum, humanize, STATUS_LABEL, unitLabel } from '../lib/format'
import type { Attachment, CaseAction, CaseDetail, CaseStatus, Rec, ReportVersion } from '../lib/types'
import { AuthImage, openFile } from '../components/AuthImage'
import { DrawingView } from '../components/DrawingView'
import { Badge, Button, Card, EmptyState, ErrorBox, InfoGrid, Loading, Modal, Select, StatusBadge, Textarea, cx, toast } from '../components/ui'
import { fmtLatLng } from '../lib/geo'
import { photoCategories, photoLabel, useConfig } from '../lib/config'
import { AssignDrawer } from '../components/AssignDrawer'
import { CaseTypeBadge } from '../components/CaseTypeBadge'
const LocationTab = lazy(() => import('./LocationTab').then((m) => ({ default: m.LocationTab })))

const PHOTO_CATS = ['EXTERIOR_PHOTO', 'INTERIOR_PHOTO', 'SITE_PHOTO', 'DOCUMENT_PHOTO']
const TABS = ['overview', 'inspection', 'measurements', 'drawings', 'photos', 'location', 'documents', 'valuation', 'review', 'reports'] as const
type Tab = (typeof TABS)[number]

const ACTION_META: Partial<Record<CaseAction, { label: string; variant: 'primary' | 'secondary' | 'danger' | 'success'; comment?: 'required' | 'optional'; confirm: string }>> = {
  start_review: { label: 'Start review', variant: 'primary', confirm: 'Mark this case as under review? The engineer will not be able to edit it.' },
  approve: { label: 'Approve', variant: 'success', comment: 'optional', confirm: 'Approve this case? It becomes read-only and the final report can be generated.' },
  request_correction: { label: 'Request correction', variant: 'secondary', comment: 'required', confirm: 'Send the case back to the engineer. Explain what must be corrected.' },
  reject: { label: 'Reject', variant: 'danger', comment: 'required', confirm: 'Reject this case permanently. Give the reason.' },
  cancel: { label: 'Cancel case', variant: 'danger', comment: 'required', confirm: 'Cancel this case. Give the reason.' },
}

export function CaseDetailPage() {
  const { id } = useParams() as { id: string }
  const [params, setParams] = useSearchParams()
  const tab = (TABS.includes(params.get('tab') as Tab) ? params.get('tab') : 'overview') as Tab
  const q = useQuery({ queryKey: ['case', id], queryFn: () => api.get<CaseDetail>(`/cases/${id}`) })

  if (q.isPending) return <Loading />
  if (q.isError) return <ErrorBox error={errorCode(q.error) === 'NOT_FOUND' ? 'Case not found.' : errorMessage(q.error)} onRetry={() => q.refetch()} />
  const c = q.data
  const photos = c.attachments.filter((a) => PHOTO_CATS.includes(a.category))
  const docs = c.attachments.filter((a) => !PHOTO_CATS.includes(a.category))
  const openComments = c.reviewComments.filter((r) => !r.resolvedAt).length
  const counts: Partial<Record<Tab, number>> = { measurements: c.measurements.length, drawings: c.drawings.length, photos: photos.length, documents: docs.length, review: openComments, reports: c.report?.versions.length ?? 0 }

  return (
    <>
      <CaseContextBar c={c} />
      <Lifecycle status={c.status} />
      <nav aria-label="Case sections" className="mb-6 flex gap-4 overflow-x-auto rounded-[8px] border border-line bg-white px-4">
        {TABS.map((t) => (
          <button key={t} onClick={() => setParams({ tab: t }, { replace: true })} aria-current={tab === t ? 'page' : undefined}
            className={cx('min-h-11 whitespace-nowrap border-b-2 py-2 text-[13px] transition-colors duration-150', tab === t ? 'border-primary font-semibold text-primary' : 'border-transparent font-medium text-muted hover:text-navy')}>
            {t === 'location' ? 'Location & Verification' : humanize(t)}
            {counts[t] ? <span className={cx('ml-1 font-mono text-xs', t === 'review' ? 'rounded-[4px] bg-ochre-container px-1.5 text-on-ochre-container' : '')}>({counts[t]})</span> : null}
          </button>
        ))}
      </nav>
      <div className="grid gap-6 xl:grid-cols-[minmax(0,1fr)_20rem]">
        <div className="min-w-0">
      {tab === 'overview' && <Overview c={c} />}
      {tab === 'inspection' && <Inspection i={c.inspection} c={c} />}
      {tab === 'measurements' && <Measurements rows={c.measurements} />}
      {tab === 'drawings' && <Drawings c={c} />}
      {tab === 'photos' && <Photos items={photos} />}
      {tab === 'location' && <Suspense fallback={<Loading />}><LocationTab c={c} photos={photos} /></Suspense>}
      {tab === 'documents' && <Documents items={docs} />}
      {tab === 'valuation' && <Valuation v={c.valuation} />}
      {tab === 'review' && <Review c={c} />}
      {tab === 'reports' && <Reports c={c} />}
        </div>
        <aside className="flex flex-col gap-4 xl:sticky xl:top-40 xl:self-start" aria-label="Case summary">
          <Readiness c={c} />
          <OpenComments c={c} onOpen={() => setParams({ tab: 'review' }, { replace: true })} />
        </aside>
      </div>
    </>
  )
}

/** Sticky header with the case identity, engineer and the actions available to the administrator. */
export function CaseContextBar({ c, compact, onDone }: { c: CaseDetail; compact?: boolean; onDone?: () => void }) {
  return (
    <div className={cx('z-10 mb-4 rounded-[8px] bg-espresso px-5 py-4 text-on-espresso', !compact && 'sticky top-[4.5rem]')}>
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div className="min-w-0">
          <div className="flex flex-wrap items-center gap-3">
            <Link to="/cases" aria-label="Back to cases" className="inline-flex h-8 w-8 items-center justify-center rounded-[6px] bg-espresso-hover text-white hover:bg-white/15"><ArrowLeft size={17} aria-hidden="true" /></Link>
            <h1 className="font-mono text-lg font-semibold text-white">{c.referenceNo}</h1>
            <StatusBadge status={c.status} />
            <CaseTypeBadge t={c.caseType} />
            {(c.priority === 'HIGH' || c.priority === 'URGENT') && <Badge tone="red">{humanize(c.priority)}</Badge>}
          </div>
          <p className="mt-1 truncate text-sm text-white">{c.title}{c.property?.ownerName ? <span className="text-on-espresso/75"> · Owner: {String(c.property.ownerName)}</span> : null}</p>
          <p className="mt-0.5 text-xs text-on-espresso/75">
            {[c.financeCompany ? `${c.financeCompany.name}${c.applicantName ? ` · Applicant: ${c.applicantName}` : ''}` : c.clientName, `Engineer: ${c.assignedTo?.fullName ?? 'unassigned'}`, c.dueDate ? `Due ${fmtDate(c.dueDate)}` : null, `Updated ${fmtDateTime(c.updatedAt)}`].filter(Boolean).join(' · ')}
          </p>
        </div>
        <div className="flex flex-wrap gap-2"><Actions c={c} onDone={onDone} /></div>
      </div>
    </div>
  )
}

const STEPS: { label: string; statuses: CaseStatus[] }[] = [
  { label: 'Created', statuses: ['NEW'] },
  { label: 'Assigned', statuses: ['ASSIGNED'] },
  { label: 'Field inspection', statuses: ['IN_PROGRESS', 'CORRECTION_REQUIRED'] },
  { label: 'Submitted', statuses: ['SUBMITTED', 'RESUBMITTED'] },
  { label: 'Under review', statuses: ['UNDER_REVIEW'] },
  { label: 'Approved', statuses: ['APPROVED'] },
]

/** Case lifecycle progress derived from the current status only (no invented dates). */
export function Lifecycle({ status }: { status: CaseStatus }) {
  if (status === 'REJECTED' || status === 'CANCELLED') {
    return <p role="status" className="mb-4 rounded-[6px] border-l-4 border-danger bg-error-container px-4 py-2.5 text-sm font-medium text-on-error-container">This case was {STATUS_LABEL[status].toLowerCase()} and is closed.</p>
  }
  const cur = STEPS.findIndex((st) => st.statuses.includes(status))
  return (
    <ol aria-label="Case progress" className="mb-4 flex overflow-x-auto rounded-[8px] border border-line bg-white px-3 py-3">
      {STEPS.map((st, i) => {
        const done = i < cur || status === 'APPROVED'
        const here = i === cur && status !== 'APPROVED'
        const warn = here && status === 'CORRECTION_REQUIRED'
        return (
          <li key={st.label} aria-current={here ? 'step' : undefined} className="flex min-w-32 flex-1 items-center gap-2 px-1">
            <span className={cx('flex h-7 w-7 shrink-0 items-center justify-center rounded-full text-xs font-semibold tabular',
              done ? 'bg-espresso text-white' : warn ? 'bg-danger text-white' : here ? 'bg-primary text-white' : 'border border-line bg-white text-muted')}>{done ? '✓' : i + 1}</span>
            <span className={cx('text-xs font-semibold', warn ? 'text-danger' : here ? 'text-primary' : done ? 'text-navy' : 'text-muted')}>{warn ? 'Correction required' : st.label}</span>
            {i < STEPS.length - 1 && <span aria-hidden="true" className={cx('mx-1 h-px flex-1', done ? 'bg-espresso' : 'bg-line')} />}
          </li>
        )
      })}
    </ol>
  )
}

/** Submission readiness from the server's completeness check. */
export function Readiness({ c }: { c: CaseDetail }) {
  const check = useQuery({ queryKey: ['submission-check', c.id, c.version], queryFn: () => api.get<{ ready: boolean; problems: string[] }>(`/cases/${c.id}/submission-check`) })
  const photos = c.attachments.filter((a) => PHOTO_CATS.includes(a.category)).length
  const rows: [string, number][] = [['Photos', photos], ['Measurements', c.measurements.length], ['Drawings', c.drawings.length], ['Documents', c.attachments.length - photos]]
  return (
    <Card title="Submission readiness">
      <ul className="mb-4 grid grid-cols-2 gap-2">
        {rows.map(([k, v]) => <li key={k} className="rounded-[6px] border border-line bg-surface-low px-3 py-2"><p className="font-mono text-lg font-semibold text-navy">{v}</p><p className="text-xs text-muted">{k}</p></li>)}
      </ul>
      {check.isPending ? <Loading /> : check.isError ? <p className="text-sm text-muted">Completeness check unavailable.</p> : check.data.problems.length === 0 ? (
        <p className="flex items-center gap-2 rounded-[6px] bg-success-container px-3 py-2 text-sm font-medium text-on-success-container"><CheckCircle2 size={16} aria-hidden="true" />All required information is present.</p>
      ) : (
        <ul className="flex flex-col divide-y divide-line text-sm">{check.data.problems.map((pr) => <li key={pr} className="flex items-start gap-2 py-2 text-danger"><AlertCircle size={16} className="mt-0.5 shrink-0" aria-hidden="true" /><span>{pr}</span></li>)}</ul>
      )}
    </Card>
  )
}

export function OpenComments({ c, onOpen }: { c: CaseDetail; onOpen?: () => void }) {
  const open = c.reviewComments.filter((r) => !r.resolvedAt)
  return (
    <Card title={`Open review comments (${open.length})`} actions={onOpen && <button className="text-sm font-semibold text-primary hover:underline" onClick={onOpen}>Open</button>}>
      {open.length === 0 ? <p className="text-sm text-muted">No open comments.</p> : (
        <ul className="flex flex-col gap-2">
          {open.slice(0, 5).map((r) => (
            <li key={r.id} className="rounded-[6px] border border-line bg-surface-low p-3">
              <p className="text-xs font-semibold text-navy">{r.author.fullName} · <span className="font-mono font-normal text-muted">{fmtDateTime(r.createdAt)}</span>{r.section ? ` · ${humanize(r.section)}` : ''}</p>
              <p className="mt-1 line-clamp-3 whitespace-pre-wrap text-sm text-navy">{r.comment}</p>
            </li>
          ))}
        </ul>
      )}
    </Card>
  )
}

function useInvalidateCase(id: string) {
  const qc = useQueryClient()
  return () => {
    qc.invalidateQueries({ queryKey: ['case', id] })
    qc.invalidateQueries({ queryKey: ['history', id] })
    qc.invalidateQueries({ queryKey: ['cases'] })
    qc.invalidateQueries({ queryKey: ['dashboard'] })
  }
}

export function Actions({ c, onDone }: { c: CaseDetail; onDone?: () => void }) {
  const inv = useInvalidateCase(c.id)
  const invalidate = () => { inv(); onDone?.() }
  const [action, setAction] = useState<CaseAction | null>(null)
  const [comment, setComment] = useState('')
  const [assignOpen, setAssignOpen] = useState(false)
  const transition = useMutation({
    mutationFn: (a: CaseAction) => api.post(`/cases/${c.id}/transitions`, { action: a, comment: comment.trim() || undefined, expectedVersion: c.version }),
    onSuccess: (_, a) => {
      toast(`${ACTION_META[a]?.label ?? a}: done`)
      setAction(null)
      setComment('')
      invalidate()
    },
    onError: (e) => {
      if (errorCode(e) === 'VERSION_CONFLICT') invalidate()
    },
  })
  const meta = action ? ACTION_META[action] : null
  const canEdit = !['APPROVED', 'REJECTED', 'CANCELLED'].includes(c.status)
  const canAssign = c.availableActions.includes('assign')

  return (
    <>
      {canEdit && <Link to={`/cases/${c.id}/edit`} className="inline-flex min-h-10 items-center rounded-[6px] border border-line bg-white px-4 text-sm font-semibold text-navy hover:bg-surface-low">Edit</Link>}
      {canAssign && <Button variant="secondary" onClick={() => setAssignOpen(true)}>{c.assignedTo ? 'Reassign' : 'Assign'}</Button>}
      {c.availableActions.filter((a) => ACTION_META[a]).map((a) => (
        <Button key={a} variant={ACTION_META[a]!.variant} onClick={() => { transition.reset(); setAction(a) }}>{ACTION_META[a]!.label}</Button>
      ))}
      <Modal open={!!action} title={meta?.label ?? ''} onClose={() => setAction(null)}
        footer={<><Button variant="secondary" onClick={() => setAction(null)}>Back</Button><Button variant={meta?.variant === 'secondary' ? 'primary' : meta?.variant} loading={transition.isPending} disabled={meta?.comment === 'required' && !comment.trim()} onClick={() => transition.mutate(action!)}>{meta?.label}</Button></>}>
        <p className="mb-4 text-sm text-slate-700">{meta?.confirm}</p>
        {transition.isError && <div className="mb-4"><ErrorBox error={errorMessage(transition.error)} /></div>}
        {meta?.comment && <Textarea label={meta.comment === 'required' ? 'Comment' : 'Comment (optional)'} required={meta.comment === 'required'} maxLength={2000} value={comment} onChange={(e) => setComment(e.target.value)} />}
      </Modal>
      {assignOpen && <AssignDrawer c={c} onClose={() => setAssignOpen(false)} onDone={invalidate} />}
    </>
  )
}

function Overview({ c }: { c: CaseDetail }) {
  const p: Rec = c.property ?? {}
  const docRefs: Rec[] = Array.isArray(p.documentRefs) ? p.documentRefs : []
  return (
    <div className="grid gap-6 lg:grid-cols-3">
      <div className="flex flex-col gap-6 lg:col-span-2">
        <Card title="Property">
          <InfoGrid rows={[
            ['Property type', p.propertyType],
            ['Address', [p.addressLine1, p.addressLine2, p.locality, p.city, p.district, p.state, p.pincode].filter(Boolean).join(', ')],
            ['Survey / plot no.', p.surveyNumber],
            ['Coordinates', p.latitude != null ? `${p.latitude}, ${p.longitude}` : null],
          ]} />
        </Card>
        <Card title="Owner & documents">
          <InfoGrid rows={[
            ['Owner', p.ownerName], ['Phone', p.ownerPhone], ['Email', p.ownerEmail], ['Ownership', p.ownershipType], ['Owner address', p.ownerAddress],
            ...docRefs.map((d, i) => [`${d.type ?? 'Document'} #${i + 1}`, `${d.number ?? ''}${d.date ? ` dated ${fmtDate(d.date)}` : ''}${d.issuedBy ? `, ${d.issuedBy}` : ''}`] as [string, string]),
          ]} />
        </Card>
      </div>
      <div className="flex flex-col gap-6">
        <Card title="Case">
          <InfoGrid rows={[
            ['Case type', c.caseType?.name], ['Finance company', c.financeCompany?.name], ['Applicant', c.applicantName], ['Finance reference', c.financeReference], ['Loan reference', c.loanReference],
            ['Priority', humanize(c.priority)], ['Purpose', c.purpose], ['Due', fmtDate(c.dueDate)], ['Assigned', fmtDateTime(c.assignedAt)],
            ['Submitted', fmtDateTime(c.submittedAt)], ['Approved', fmtDateTime(c.approvedAt)], ['Created by', c.createdBy?.fullName],
          ]} />
          {c.instructions && <div className="mt-4"><p className="text-xs text-muted">Instructions</p><p className="whitespace-pre-wrap text-sm">{c.instructions}</p></div>}
        </Card>
      </div>
    </div>
  )
}

/** Stage reached on site, shown against the case type's configured stages. */
export function StageTracker({ stages, current, progress, required }: { stages: string[]; current?: string | null; progress?: number | null; required?: boolean }) {
  const at = current ? stages.indexOf(current) : -1
  return (
    <Card title="Construction stage" actions={required ? <Badge tone="amber">Required for submission</Badge> : undefined}>
      {current ? (
        <p className="mb-4 text-sm">Stage reached: <strong className="text-navy">{current}</strong>{progress != null && <span className="text-muted"> · {progress}% complete (engineer's estimate)</span>}</p>
      ) : <p className="mb-4 text-sm text-muted">The engineer has not recorded the construction stage yet.</p>}
      {current && at < 0 && <p className="mb-3 text-xs text-warning">This stage is no longer in the case type's list; it is shown as recorded.</p>}
      <ol className="flex flex-col gap-1.5 sm:flex-row sm:flex-wrap" aria-label="Construction stages">
        {stages.map((st, idx) => (
          <li key={st} aria-current={idx === at ? 'step' : undefined}
            className={cx('flex items-center gap-2 rounded-full border px-3 py-1 text-xs font-semibold', idx < at ? 'border-success/40 bg-success-container text-on-success-container' : idx === at ? 'border-primary bg-primary text-white' : 'border-line text-muted')}>
            <span className="tabular">{idx < at ? '✓' : idx + 1}</span>{st}
          </li>
        ))}
      </ol>
      {progress != null && (
        <div className="mt-4 h-2 w-full rounded-full bg-surface-container" role="progressbar" aria-valuenow={progress} aria-valuemin={0} aria-valuemax={100} aria-label="Stage completion">
          <div className="h-full rounded-full bg-primary" style={{ width: `${progress}%` }} />
        </div>
      )}
    </Card>
  )
}

function Inspection({ i, c }: { i: Rec | null; c: CaseDetail }) {
  const stages = c.caseType?.stages ?? []
  const tracker = stages.length > 0 || i?.constructionStage ? <StageTracker stages={stages} current={i?.constructionStage} progress={i?.stageProgress} required={c.caseType?.requireStage} /> : null
  if (!i) return <div className="flex flex-col gap-6">{tracker}<Card><EmptyState title="No site inspection yet" message="The engineer records it from the mobile app." /></Card></div>
  const floors: Rec[] = Array.isArray(i.floorDetails) ? i.floorDetails : []
  return (
    <div className="flex flex-col gap-6">
      {tracker}
      <Card title="Site inspection">
        <InfoGrid rows={[
          ['Inspected on', fmtDateTime(i.inspectedAt)], ['Site coordinates', i.siteLatitude != null ? `${i.siteLatitude}, ${i.siteLongitude}` : null],
          ['Construction type', i.constructionType], ['Building condition', i.buildingCondition], ['Building age', i.buildingAgeYears != null ? `${i.buildingAgeYears} years` : null],
          ['Floors', i.numberOfFloors], ['Road access', i.roadAccess], ['Road width', i.roadWidth != null ? `${fmtNum(i.roadWidth, 2)} ${unitLabel(i.roadWidthUnit)}` : null],
          ['Amenities', (i.amenities ?? []).join(', ')], ['Surroundings', i.surroundings],
        ]} />
        {i.observations && <div className="mt-4"><p className="text-xs text-muted">Observations</p><p className="whitespace-pre-wrap text-sm">{i.observations}</p></div>}
      </Card>
      {floors.length > 0 && (
        <Card title="Floors" padded={false}>
          <Table head={['Floor', 'Use', 'Area', 'Construction', 'Remarks']} rows={floors.map((f) => [f.floor, f.use, f.area != null ? `${fmtNum(f.area)} ${unitLabel(f.areaUnit)}` : '—', f.construction, f.remarks])} />
        </Card>
      )}
    </div>
  )
}

function Table({ head, rows }: { head: string[]; rows: React.ReactNode[][] }) {
  return (
    <div className="overflow-x-auto">
      <table className="w-full text-left text-sm">
        <thead className="bg-slate-50 text-xs uppercase text-muted"><tr>{head.map((h) => <th key={h} className="px-4 py-3 font-semibold">{h}</th>)}</tr></thead>
        <tbody className="divide-y divide-line">{rows.map((r, i) => <tr key={i}>{r.map((v, j) => <td key={j} className="px-4 py-3">{v === null || v === undefined || v === '' ? '—' : v}</td>)}</tr>)}</tbody>
      </table>
    </div>
  )
}

function Measurements({ rows }: { rows: Rec[] }) {
  if (!rows.length) return <Card><EmptyState title="No measurements recorded" /></Card>
  const totals = new Map<string, number>()
  for (const m of rows) if (m.area != null && m.category === 'ROOM') totals.set(m.areaUnit, (totals.get(m.areaUnit) ?? 0) + Number(m.area))
  return (
    <Card title="Measurements" padded={false}>
      <Table head={['Category', 'Item', 'Floor', 'Dimensions', 'Area', 'Remarks']} rows={rows.map((m) => [
        humanize(m.category), m.label, m.floor,
        m.length != null ? `${fmtNum(m.length)} × ${fmtNum(m.width)}${m.height != null ? ` × ${fmtNum(m.height)}` : ''} ${unitLabel(m.lengthUnit)}` : '—',
        m.area != null ? <span className="font-semibold">{fmtNum(m.area)} {unitLabel(m.areaUnit)}</span> : '—', m.remarks,
      ])} />
      {totals.size > 0 && <p className="border-t border-line px-4 py-3 text-sm text-muted">Total room area: {[...totals].map(([u, v]) => `${fmtNum(v)} ${unitLabel(u)}`).join(' + ')}</p>}
      <p className="border-t border-line px-4 py-3 text-xs text-muted">Areas are calculated only from the dimensions the engineer entered.</p>
    </Card>
  )
}

function Drawings({ c }: { c: CaseDetail }) {
  if (!c.drawings.length) return <Card><EmptyState title="No drawings" message="Drawings are created in the mobile app's drawing editor." /></Card>
  return (
    <div className="grid gap-6 lg:grid-cols-2">
      {c.drawings.map((d) => (
        <Card key={d.id} title={d.name} actions={d.previewFileId && <Button variant="ghost" onClick={() => openFile(`/attachments/${d.previewFileId}/content`, `${d.name}.png`, true).catch((e) => toast(errorMessage(e), true))}>Download PNG</Button>}>
          <DrawingView doc={d.data} className="h-80 w-full rounded border border-line" />
          <p className="mt-3 text-sm">
            Total boundary area: {d.totalArea != null ? <strong>{fmtNum(d.totalArea)} {unitLabel(d.areaUnit)}</strong> : <span className="text-muted">not calculable (needs measured lengths with a validated scale, or manual area)</span>}
          </p>
        </Card>
      ))}
    </div>
  )
}

function Photos({ items }: { items: Attachment[] }) {
  const [open, setOpen] = useState<Attachment | null>(null)
  const cfg = useConfig()
  if (!items.length) return <Card><EmptyState title="No photographs" /></Card>
  // Grouped by the photo catalogue (report order); older photos fall back to their legacy category.
  const order = photoCategories(cfg.data).map((x) => x.id)
  const keyOf = (a: Attachment) => (a.photoCategory && order.includes(a.photoCategory) ? a.photoCategory : a.category)
  const keys = [...order, ...PHOTO_CATS]
  const groups = keys.map((k) => [k, items.filter((a) => keyOf(a) === k)] as const).filter(([, xs]) => xs.length)
  const title = (k: string) => (order.includes(k) ? photoLabel(cfg.data, k) : humanize(k))
  return (
    <div className="flex flex-col gap-6">
      {groups.map(([cat, xs]) => (
        <Card key={cat} title={`${title(cat)} (${xs.length})`}>
          <div className="grid grid-cols-2 gap-4 sm:grid-cols-3 lg:grid-cols-4">
            {xs.map((a) => (
              <button key={a.id} className="overflow-hidden rounded-[6px] border border-line bg-white text-left transition-colors duration-150 hover:border-primary" onClick={() => setOpen(a)}>
                <AuthImage url={`/attachments/${a.id}/thumbnail`} alt={a.caption ?? a.originalName} className="aspect-[4/3] w-full object-cover" />
                <div className="p-2">
                  <p className="truncate text-xs font-semibold text-navy">{a.caption ?? (a.photoSubcategory ? photoLabel(cfg.data, a.photoCategory, a.photoSubcategory) : a.originalName)}</p>
                  <p className="flex items-center justify-between gap-2 font-mono text-[11px] text-muted"><span className="truncate">{fmtDateTime(a.capturedAt ?? a.createdAt)}</span>{a.latitude ? <span className="shrink-0 text-success">GPS ✓</span> : null}</p>
                </div>
              </button>
            ))}
          </div>
        </Card>
      ))}
      <Modal open={!!open} wide title={open?.caption ?? open?.originalName ?? ''} onClose={() => setOpen(null)}
        footer={open && <Button variant="secondary" onClick={() => openFile(`/attachments/${open.id}/content`, open.originalName, true)}>Download original</Button>}>
        {open && (
          <>
            <AuthImage url={`/attachments/${open.id}/content`} alt={open.caption ?? open.originalName} className="max-h-[60vh] w-full object-contain" />
            <div className="mt-3"><InfoGrid rows={[['Category', open.photoCategory ? photoLabel(cfg.data, open.photoCategory, open.photoSubcategory) : humanize(open.category)], ['Captured', fmtDateTime(open.capturedAt)], ['GPS', open.latitude ? `${fmtLatLng(open.latitude, open.longitude)}${open.gpsAccuracy ? ` ±${Number(open.gpsAccuracy).toFixed(1)} m` : ''}` : 'No GPS location'], ['Size', fmtBytes(open.sizeBytes)]]} /></div>
          </>
        )}
      </Modal>
    </div>
  )
}

function Documents({ items }: { items: Attachment[] }) {
  if (!items.length) return <Card><EmptyState title="No documents" /></Card>
  return (
    <Card title="Documents & files" padded={false}>
      <ul className="divide-y divide-line">
        {items.map((a) => (
          <li key={a.id} className="flex flex-wrap items-center justify-between gap-3 px-5 py-3">
            <div className="min-w-0">
              <p className="truncate font-medium">{a.caption ?? a.originalName}</p>
              <p className="text-xs text-muted">{humanize(a.category)} · {a.mimeType === 'application/pdf' ? 'PDF' : 'Image'} · {fmtBytes(a.sizeBytes)} · {fmtDateTime(a.createdAt)}</p>
            </div>
            <div className="flex gap-2">
              <Button variant="secondary" onClick={() => openFile(`/attachments/${a.id}/content`, a.originalName).catch((e) => toast(errorMessage(e), true))}>View</Button>
              <Button variant="ghost" onClick={() => openFile(`/attachments/${a.id}/content`, a.originalName, true).catch((e) => toast(errorMessage(e), true))}>Download</Button>
            </div>
          </li>
        ))}
      </ul>
    </Card>
  )
}

function Valuation({ v }: { v: Rec | null }) {
  if (!v) return <Card><EmptyState title="No valuation details yet" message="Valuation figures are entered by the engineer; the platform never estimates them." /></Card>
  return (
    <Card title="Valuation (as entered by the engineer)">
      <InfoGrid rows={[
        ['Land area', v.landArea != null ? `${fmtNum(v.landArea)} ${unitLabel(v.landAreaUnit)}` : null], ['Land rate', v.landRate != null ? fmtMoney(v.landRate) : null],
        ['Land value', v.landValue != null ? fmtMoney(v.landValue) : null], ['Built-up area', v.buildingArea != null ? `${fmtNum(v.buildingArea)} ${unitLabel(v.buildingAreaUnit)}` : null],
        ['Construction rate', v.buildingRate != null ? fmtMoney(v.buildingRate) : null], ['Depreciation', v.depreciationPct != null ? `${fmtNum(v.depreciationPct, 2)} %` : null],
        ['Building value', v.buildingValue != null ? fmtMoney(v.buildingValue) : null], ['Fair market value', v.marketValue != null ? fmtMoney(v.marketValue) : null],
        ['Guideline value', v.guidelineValue != null ? fmtMoney(v.guidelineValue) : null], ['Realizable value', v.realizableValue != null ? fmtMoney(v.realizableValue) : null],
        ['Distress value', v.distressValue != null ? fmtMoney(v.distressValue) : null],
      ]} />
      {v.remarks && <div className="mt-4"><p className="text-xs text-muted">Remarks</p><p className="whitespace-pre-wrap text-sm">{v.remarks}</p></div>}
    </Card>
  )
}

function Review({ c }: { c: CaseDetail }) {
  const invalidate = useInvalidateCase(c.id)
  const [section, setSection] = useState('')
  const [comment, setComment] = useState('')
  const history = useQuery({ queryKey: ['history', c.id], queryFn: () => api.get<{ id: string; fromStatus: CaseStatus | null; toStatus: CaseStatus; comment?: string | null; createdAt: string; changedBy: { fullName: string } }[]>(`/cases/${c.id}/history`) })
  const add = useMutation({
    mutationFn: () => api.post(`/cases/${c.id}/review-comments`, { section: section || undefined, comment: comment.trim() }),
    onSuccess: () => { setComment(''); invalidate(); toast('Comment added; the engineer has been notified') },
  })
  const resolve = useMutation({ mutationFn: (cid: string) => api.post(`/cases/${c.id}/review-comments/${cid}/resolve`), onSuccess: invalidate, onError: (e) => toast(errorMessage(e), true) })
  const locked = ['APPROVED', 'REJECTED', 'CANCELLED'].includes(c.status)
  return (
    <div className="grid gap-6 lg:grid-cols-2">
      <Card title="Review comments">
        {!locked && (
          <form className="mb-6 flex flex-col gap-3" onSubmit={(e) => { e.preventDefault(); if (comment.trim()) add.mutate() }}>
            {add.isError && <ErrorBox error={errorMessage(add.error)} />}
            <Select label="Section" value={section} onChange={(e) => setSection(e.target.value)} placeholder="General" options={['property', 'owner', 'inspection', 'measurements', 'drawings', 'photos', 'documents', 'valuation'].map((s) => ({ value: s, label: humanize(s) }))} />
            <Textarea label="Comment" maxLength={2000} value={comment} onChange={(e) => setComment(e.target.value)} />
            <div><Button type="submit" loading={add.isPending} disabled={!comment.trim()}>Add comment</Button></div>
          </form>
        )}
        {c.reviewComments.length === 0 ? <p className="text-sm text-muted">No comments yet.</p> : (
          <ul className="flex flex-col gap-3">
            {c.reviewComments.map((r) => (
              <li key={r.id} className={cx('rounded-md border p-3', r.resolvedAt ? 'border-line bg-slate-50' : 'border-amber-200 bg-amber-50')}>
                <div className="flex items-start justify-between gap-2">
                  <p className="text-xs font-semibold text-navy">{r.author.fullName} · <span className="font-mono font-normal text-muted">{fmtDateTime(r.createdAt)}</span>{r.section ? ` · ${humanize(r.section)}` : ''}</p>
                  {r.resolvedAt ? <Badge tone="green">Resolved</Badge> : !locked && <button className="text-xs font-semibold text-teal hover:underline" onClick={() => resolve.mutate(r.id)}>Mark resolved</button>}
                </div>
                <p className="mt-1 whitespace-pre-wrap text-sm">{r.comment}</p>
              </li>
            ))}
          </ul>
        )}
      </Card>
      <Card title="Status history">
        {history.isPending ? <Loading /> : history.isError ? <ErrorBox error={errorMessage(history.error)} /> : (
          <ol className="relative flex flex-col gap-4 border-l border-line pl-5">
            {history.data.map((h) => (
              <li key={h.id}>
                <span className="absolute -left-1.5 mt-1.5 h-3 w-3 rounded-full border-2 border-white bg-teal" />
                <p className="text-sm font-medium">{h.fromStatus ? `${STATUS_LABEL[h.fromStatus]} → ` : ''}{STATUS_LABEL[h.toStatus]}</p>
                <p className="text-xs text-muted">{h.changedBy.fullName} · {fmtDateTime(h.createdAt)}</p>
                {h.comment && <p className="mt-1 whitespace-pre-wrap text-sm text-slate-700">{h.comment}</p>}
              </li>
            ))}
          </ol>
        )}
      </Card>
    </div>
  )
}

const REPORTABLE: CaseStatus[] = ['SUBMITTED', 'UNDER_REVIEW', 'RESUBMITTED', 'APPROVED']

function Reports({ c }: { c: CaseDetail }) {
  const invalidate = useInvalidateCase(c.id)
  const versions: ReportVersion[] = c.report?.versions ?? []
  const latest = Math.max(0, ...versions.map((v) => v.versionNo))
  const gen = useMutation({
    mutationFn: () => api.post<ReportVersion>(`/cases/${c.id}/reports`),
    onSuccess: (v) => { invalidate(); toast(`Report v${v.versionNo} generated${v.isFinal ? ' (final)' : ' (draft)'}`) },
  })
  const name = (v: ReportVersion) => `${c.referenceNo}-valuation-report-v${v.versionNo}${v.isFinal ? '' : '-draft'}.pdf`
  return (
    <Card title="Valuation reports" actions={REPORTABLE.includes(c.status) && <Button loading={gen.isPending} onClick={() => gen.mutate()}>{c.status === 'APPROVED' ? 'Generate final report' : 'Generate draft'}</Button>}>
      {gen.isError && <div className="mb-4"><ErrorBox error={errorMessage(gen.error)} /></div>}
      {!REPORTABLE.includes(c.status) && <p className="mb-4 text-sm text-muted">Reports can be generated once the engineer has submitted the case.</p>}
      {c.status !== 'APPROVED' && REPORTABLE.includes(c.status) && <p className="mb-4 text-sm text-muted">Drafts are watermarked and visible to administrators only. After approval, a final report is generated for the engineer and client.</p>}
      {versions.length === 0 ? <p className="text-sm text-muted">No reports generated yet.</p> : (
        <ul className="flex flex-col gap-3">
          {versions.map((v) => (
            <li key={v.id} className={cx('flex flex-wrap items-center justify-between gap-3 rounded-[6px] p-3.5', v.versionNo === latest ? 'border-2 border-primary bg-primary-container/30' : 'border border-line bg-white')}>
              <div>
                <p className="flex items-center gap-2 font-semibold text-navy">Version {v.versionNo} {v.isFinal ? <Badge tone="green">Final</Badge> : <Badge tone="amber">Draft</Badge>}{v.versionNo !== latest && <Lock size={14} className="text-muted" aria-label="Locked version" />}</p>
                <p className="font-mono text-xs text-muted">{fmtDateTime(v.createdAt)} · case was {STATUS_LABEL[v.caseStatus]} · {fmtBytes(v.sizeBytes)}{v.generatedBy ? ` · by ${v.generatedBy.fullName}` : ''}</p>
              </div>
              <div className="flex gap-2">
                <Button variant="secondary" onClick={() => openFile(`/reports/versions/${v.id}/content`, name(v)).catch((e) => toast(errorMessage(e), true))}>View</Button>
                <Button variant="ghost" onClick={() => openFile(`/reports/versions/${v.id}/content?download=true`, name(v), true).catch((e) => toast(errorMessage(e), true))}>Download</Button>
              </div>
            </li>
          ))}
        </ul>
      )}
      {versions.length > 1 && <p className="mt-4 flex items-start gap-2 rounded-[6px] border border-line bg-surface-low p-3 text-sm text-muted"><ShieldCheck size={16} className="mt-0.5 shrink-0 text-navy" aria-hidden="true" />Earlier report versions are kept unchanged for audit.</p>}
    </Card>
  )
}
