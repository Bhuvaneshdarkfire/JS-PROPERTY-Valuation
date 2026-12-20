import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState } from 'react'
import { useNavigate } from 'react-router'
import { api, errorMessage } from '../lib/api'
import { fmtDateTime } from '../lib/format'
import type { Paginated } from '../lib/types'
import { Button, Card, EmptyState, ErrorBox, Loading, Pagination, cx } from '../components/ui'
import { PageHeader } from '../components/Layout'

interface Notification { id: string; type: string; title: string; body: string; caseId?: string | null; readAt?: string | null; createdAt: string }

export function NotificationsPage() {
  const [page, setPage] = useState(1)
  const qc = useQueryClient()
  const nav = useNavigate()
  const q = useQuery({ queryKey: ['notifications', page], queryFn: () => api.get<Paginated<Notification>>('/notifications', { page, limit: 20 }) })
  const refresh = () => qc.invalidateQueries({ queryKey: ['notifications'] })
  const readAll = useMutation({ mutationFn: () => api.post('/notifications/read-all'), onSuccess: refresh })
  const open = async (n: Notification) => {
    if (!n.readAt) await api.post(`/notifications/${n.id}/read`).catch(() => undefined)
    refresh()
    if (n.caseId) nav(`/cases/${n.caseId}`)
  }
  return (
    <>
      <PageHeader title="Notifications" actions={<Button variant="secondary" loading={readAll.isPending} onClick={() => readAll.mutate()}>Mark all as read</Button>} />
      <Card padded={false}>
        {q.isPending ? <Loading /> : q.isError ? <div className="p-4"><ErrorBox error={errorMessage(q.error)} /></div> : q.data.data.length === 0 ? <EmptyState title="No notifications" /> : (
          <ul className="divide-y divide-line">
            {q.data.data.map((n) => (
              <li key={n.id}>
                <button onClick={() => open(n)} className={cx('flex w-full items-start gap-3 px-5 py-4 text-left hover:bg-slate-50', !n.readAt && 'bg-teal-light/50')}>
                  <span className={cx('mt-1.5 h-2 w-2 shrink-0 rounded-full', n.readAt ? 'bg-transparent' : 'bg-primary')} />
                  <span className="min-w-0">
                    <span className={cx('block text-sm', !n.readAt && 'font-semibold')}>{n.title}</span>
                    <span className="block text-sm text-slate-600">{n.body}</span>
                    <span className="block text-xs text-muted">{fmtDateTime(n.createdAt)}</span>
                  </span>
                </button>
              </li>
            ))}
          </ul>
        )}
        {q.data && <Pagination page={q.data.meta.page} totalPages={q.data.meta.totalPages} total={q.data.meta.total} onPage={setPage} />}
      </Card>
    </>
  )
}
