import { keepPreviousData, useQuery, useQueryClient } from '@tanstack/react-query'
import { ArrowLeft, ExternalLink, Search } from 'lucide-react'
import { useEffect, useState } from 'react'
import { Link, useSearchParams } from 'react-router'
import { api, errorCode, errorMessage } from '../lib/api'
import { fmtDateTime, humanize, STATUS_LABEL } from '../lib/format'
import type { CaseDetail, CaseListItem, Paginated, Rec } from '../lib/types'
import { Card, EmptyState, ErrorBox, InfoGrid, Loading, Pagination, cx } from '../components/ui'
import { REVIEW_STATUSES } from '../components/Layout'
import { CaseContextBar, OpenComments, Readiness } from './CaseDetailPage'
import { CaseTypeBadge } from '../components/CaseTypeBadge'

/** Cases waiting for an administrator: list on the left, review panel and decisions on the right. */
export function ReviewQueuePage() {
  const [params, setParams] = useSearchParams()
  const selected = params.get('case')
  const page = Number(params.get('page') ?? 1)
  const [search, setSearch] = useState('')
  const [term, setTerm] = useState('')
  useEffect(() => {
    const t = setTimeout(() => setTerm(search.trim()), 350)
    return () => clearTimeout(t)
  }, [search])
  const qc = useQueryClient()

  const list = useQuery({
    queryKey: ['cases', 'review-queue', page, term],
    // Oldest first: the case that has waited longest is reviewed first.
    queryFn: () => api.get<Paginated<CaseListItem>>('/cases', { status: REVIEW_STATUSES, page, limit: 20, sort: 'updatedAt', order: 'asc', search: term || undefined }),
    placeholderData: keepPreviousData,
    refetchInterval: 60_000,
  })
  const select = (id: string | null) => {
    const next = new URLSearchParams(params)
    if (id) next.set('case', id)
    else next.delete('case')
    setParams(next, { replace: true })
  }
  const refresh = () => { qc.invalidateQueries({ queryKey: ['cases'] }); qc.invalidateQueries({ queryKey: ['dashboard'] }) }

  return (
    <div className="grid gap-6 lg:grid-cols-[22rem_minmax(0,1fr)]">
      <section aria-label="Review queue" className={cx('flex flex-col gap-3', selected && 'hidden lg:flex')}>
        <div>
          <h1 className="font-display text-[22px] font-bold leading-7 tracking-tight text-navy">Review Queue</h1>
          <p className="text-[13px] text-muted">{list.data ? `${list.data.meta.total} case${list.data.meta.total === 1 ? '' : 's'} submitted, resubmitted or under review · oldest first` : 'Loading…'}</p>
        </div>
        <div className="relative flex items-center">
          <Search size={18} className="pointer-events-none absolute left-3 text-muted" aria-hidden="true" />
          <input type="search" aria-label="Search the queue" placeholder="Reference, owner, applicant…" value={search} onChange={(e) => setSearch(e.target.value)}
            className="min-h-11 w-full rounded-[6px] border border-line bg-white pl-9 pr-3 text-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary/20" />
        </div>
        <div>
          {list.isPending ? <Loading /> : list.isError ? <div className="p-4"><ErrorBox error={errorMessage(list.error)} onRetry={() => list.refetch()} /></div> : list.data.data.length === 0 ? (
            <EmptyState title={term ? 'No matching cases' : 'Queue is empty'} message={term ? 'Try another search.' : 'Submitted cases will appear here for review.'} />
          ) : (
            <ul className="flex flex-col gap-3">
              {list.data.data.map((c) => {
                const waitedH = (Date.now() - new Date(c.updatedAt).getTime()) / 3_600_000
                return (
                <li key={c.id}>
                  <button type="button" onClick={() => select(c.id)} aria-current={selected === c.id ? 'true' : undefined}
                    className={cx('flex w-full flex-col gap-1.5 rounded-[8px] border border-line p-4 text-left transition-colors duration-150', selected === c.id ? 'border-l-4 border-l-primary bg-surface-low' : 'bg-white hover:bg-surface-low')}>
                    <span className="flex items-center justify-between gap-2">
                      <span className={cx('font-mono text-[13px] font-medium', selected === c.id ? 'text-primary' : 'text-navy')}>{c.referenceNo}</span>
                      <span title="Time since last update" className={cx('rounded-[6px] px-2 py-0.5 font-mono text-[11px]', waitedH > 24 ? 'bg-error-container text-on-error-container' : 'bg-ochre-container text-on-ochre-container')}>Waiting {waitedH >= 24 ? `${Math.floor(waitedH / 24)}d ${Math.floor(waitedH % 24)}h` : `${Math.floor(waitedH)}h`}</span>
                    </span>
                    <span className="w-fit rounded-[4px] bg-neutral-container px-2 py-0.5 text-[11px] font-semibold text-on-neutral-container">{STATUS_LABEL[c.status]}</span>
                    <span className="flex items-center gap-2 truncate text-sm text-navy"><span className="truncate">{c.property?.ownerName ?? c.applicantName ?? c.title}</span><CaseTypeBadge t={c.caseType} /></span>
                    <span className="truncate text-xs text-muted">{[c.assignedTo?.fullName, [c.property?.locality, c.property?.city].filter(Boolean).join(', ')].filter(Boolean).join(' · ') || '—'}</span>
                    <span className="font-mono text-xs text-muted">Updated {fmtDateTime(c.updatedAt)}{(c._count?.reviewComments ?? 0) > 0 ? ` · ${c._count!.reviewComments} open comment${c._count!.reviewComments > 1 ? 's' : ''}` : ''}</span>
                  </button>
                </li>
                )
              })}
            </ul>
          )}
          {list.data && <Pagination page={list.data.meta.page} totalPages={list.data.meta.totalPages} total={list.data.meta.total} onPage={(p) => { const n = new URLSearchParams(params); n.set('page', String(p)); setParams(n, { replace: true }) }} />}
        </div>
      </section>
      <section aria-label="Review panel" className={cx('min-w-0', !selected && 'hidden lg:block')}>
        {selected ? <ReviewPanel id={selected} onBack={() => select(null)} onDone={refresh} /> : (
          <Card><EmptyState title="Select a case to review" message="Pick a case from the queue to see its inspection summary, completeness and comments, and to record a decision." /></Card>
        )}
      </section>
    </div>
  )
}

function ReviewPanel({ id, onBack, onDone }: { id: string; onBack: () => void; onDone: () => void }) {
  const q = useQuery({ queryKey: ['case', id], queryFn: () => api.get<CaseDetail>(`/cases/${id}`) })
  if (q.isPending) return <Loading />
  if (q.isError) return <ErrorBox error={errorCode(q.error) === 'NOT_FOUND' ? 'Case not found.' : errorMessage(q.error)} onRetry={() => q.refetch()} />
  const c = q.data
  const p: Rec = c.property ?? {}
  const i: Rec = c.inspection ?? {}
  const inQueue = ['SUBMITTED', 'RESUBMITTED', 'UNDER_REVIEW'].includes(c.status)
  return (
    <div className="flex flex-col gap-4">
      <div className="flex items-center justify-between gap-3">
        <button type="button" onClick={onBack} className="inline-flex min-h-10 items-center gap-1.5 text-sm font-semibold text-primary lg:hidden"><ArrowLeft size={16} aria-hidden="true" />Back to queue</button>
        <Link to={`/cases/${c.id}`} className="ml-auto inline-flex items-center gap-1.5 text-sm font-semibold text-primary hover:underline">Open full workspace<ExternalLink size={14} aria-hidden="true" /></Link>
      </div>
      <CaseContextBar c={c} compact onDone={onDone} />
      {!inQueue && <p role="status" className="rounded-[6px] border-l-4 border-ochre bg-ochre-container px-4 py-2.5 text-sm text-on-ochre-container">This case is now {STATUS_LABEL[c.status].toLowerCase()} and has left the review queue.</p>}
      <div className="grid gap-4 xl:grid-cols-2">
        <Card title="Property snapshot">
          <InfoGrid rows={[
            ['Property type', p.propertyType ? humanize(String(p.propertyType)) : null],
            ['Address', [p.addressLine1, p.locality, p.city, p.pincode].filter(Boolean).join(', ')],
            ['Owner', p.ownerName],
            ['Survey / plot no.', p.surveyNumber],
          ]} />
        </Card>
        <Card title="Inspection snapshot">
          <InfoGrid rows={[
            ['Inspected', i.inspectedAt ? fmtDateTime(String(i.inspectedAt)) : null],
            ['Submitted', fmtDateTime(c.submittedAt)],
            ['Engineer', c.assignedTo?.fullName],
            ['Construction', [i.constructionType, i.buildingCondition].filter(Boolean).map((v) => humanize(String(v))).join(' · ')],
            ['Floors', i.numberOfFloors],
          ]} />
        </Card>
        <Readiness c={c} />
        <OpenComments c={c} />
      </div>
    </div>
  )
}
