import { keepPreviousData, useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import { Link } from 'react-router'
import { api, errorMessage } from '../lib/api'
import { fmtDateTime } from '../lib/format'
import type { Paginated } from '../lib/types'
import { Card, EmptyState, ErrorBox, Input, Loading, Pagination, Select } from '../components/ui'
import { PageHeader } from '../components/Layout'

interface AuditRow { id: string; action: string; entity: string; entityId?: string | null; metadata: Record<string, unknown>; ipAddress?: string | null; createdAt: string; user?: { fullName: string; email: string } | null }

export function AuditPage() {
  const [page, setPage] = useState(1)
  const [search, setSearch] = useState('')
  const [entity, setEntity] = useState('')
  const q = useQuery({
    queryKey: ['audit', page, search, entity],
    queryFn: () => api.get<Paginated<AuditRow>>('/audit-logs', { page, limit: 50, search: search || undefined, entity: entity || undefined }),
    placeholderData: keepPreviousData,
  })
  return (
    <>
      <PageHeader title="Audit log" subtitle="Security-relevant activity: sign-ins, workflow changes, edits, uploads and report downloads" />
      <Card padded={false}>
        <div className="grid gap-3 border-b border-line p-4 sm:grid-cols-3">
          <Input label="Search" placeholder="Action or user name" value={search} onChange={(e) => { setSearch(e.target.value); setPage(1) }} />
          <Select label="Entity" value={entity} onChange={(e) => { setEntity(e.target.value); setPage(1) }} placeholder="All" options={['case', 'user', 'attachment', 'report_version', 'organization'].map((v) => ({ value: v, label: v }))} />
        </div>
        {q.isPending ? <Loading /> : q.isError ? <div className="p-4"><ErrorBox error={errorMessage(q.error)} /></div> : q.data.data.length === 0 ? <EmptyState title="No entries" /> : (
          <div className="overflow-x-auto">
            <table className="w-full text-left text-sm">
              <thead className="border-b border-line bg-surface-low text-xs uppercase tracking-wide text-navy"><tr>{['Time', 'User', 'Action', 'Target', 'Details', 'IP'].map((h) => <th key={h} className="px-4 py-3 font-semibold">{h}</th>)}</tr></thead>
              <tbody className="divide-y divide-line">
                {q.data.data.map((r) => (
                  <tr key={r.id}>
                    <td className="px-4 py-2 whitespace-nowrap">{fmtDateTime(r.createdAt)}</td>
                    <td className="px-4 py-2">{r.user?.fullName ?? <span className="text-muted">System / anonymous</span>}</td>
                    <td className="px-4 py-2 font-mono text-xs">{r.action}</td>
                    <td className="px-4 py-2">{r.entity === 'case' && r.entityId ? <Link className="text-teal hover:underline" to={`/cases/${r.entityId}`}>case</Link> : r.entity}</td>
                    <td className="max-w-xs truncate px-4 py-2 font-mono text-xs text-muted" title={JSON.stringify(r.metadata)}>{Object.keys(r.metadata ?? {}).length ? JSON.stringify(r.metadata) : ''}</td>
                    <td className="px-4 py-2 text-xs text-muted">{r.ipAddress ?? ''}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        {q.data && <Pagination page={q.data.meta.page} totalPages={q.data.meta.totalPages} total={q.data.meta.total} onPage={setPage} />}
      </Card>
    </>
  )
}
