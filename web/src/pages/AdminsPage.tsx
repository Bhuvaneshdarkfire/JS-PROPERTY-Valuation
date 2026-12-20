import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState, type FormEvent } from 'react'
import { api, errorMessage } from '../lib/api'
import { useAuth } from '../lib/auth'
import { fmtDateTime, PASSWORD_HINT, PASSWORD_RULE } from '../lib/format'
import type { Paginated, Role } from '../lib/types'
import { Badge, Button, Card, ErrorBox, Input, Loading, Modal, Pagination, toast } from '../components/ui'
import { PageHeader } from '../components/Layout'

interface User { id: string; email: string; fullName: string; phone?: string | null; isActive: boolean; lastLoginAt?: string | null; role: { code: Role } }

export function AdminsPage() {
  const { user: me } = useAuth()
  const [page, setPage] = useState(1)
  const [open, setOpen] = useState(false)
  const qc = useQueryClient()
  const q = useQuery({ queryKey: ['users', page], queryFn: () => api.get<Paginated<User>>('/users', { page, limit: 20 }) })
  const toggle = useMutation({
    mutationFn: (u: User) => api.patch(`/users/${u.id}/active`, { isActive: !u.isActive }),
    onSuccess: () => qc.invalidateQueries({ queryKey: ['users'] }),
    onError: (e) => toast(errorMessage(e), true),
  })
  return (
    <>
      <PageHeader title="Users" subtitle="All accounts in your organization. Create engineers from the Engineers page." actions={<Button onClick={() => setOpen(true)}>Add administrator</Button>} />
      <Card padded={false}>
        {q.isPending ? <Loading /> : q.isError ? <div className="p-4"><ErrorBox error={errorMessage(q.error)} /></div> : (
          <div className="overflow-x-auto">
            <table className="w-full text-left text-sm">
              <thead className="border-b border-line bg-surface-low text-xs uppercase tracking-wide text-navy"><tr>{['Name', 'Role', 'Last sign-in', 'Status', ''].map((h) => <th key={h} className="px-4 py-3 font-semibold">{h}</th>)}</tr></thead>
              <tbody className="divide-y divide-line">
                {q.data.data.map((u) => (
                  <tr key={u.id}>
                    <td className="px-4 py-3"><p className="font-medium">{u.fullName}</p><p className="text-xs text-muted">{u.email}</p></td>
                    <td className="px-4 py-3"><Badge tone={u.role.code === 'ADMIN' ? 'teal' : 'slate'}>{u.role.code === 'ADMIN' ? 'Administrator' : 'Engineer'}</Badge></td>
                    <td className="px-4 py-3">{fmtDateTime(u.lastLoginAt)}</td>
                    <td className="px-4 py-3">{u.isActive ? <Badge tone="green">Active</Badge> : <Badge>Inactive</Badge>}</td>
                    <td className="px-4 py-3 text-right">
                      {u.id !== me?.id && <button className="rounded px-2 py-1 text-xs font-semibold text-danger hover:bg-red-50" onClick={() => { if (confirm(`${u.isActive ? 'Deactivate' : 'Reactivate'} ${u.fullName}?`)) toggle.mutate(u) }}>{u.isActive ? 'Deactivate' : 'Activate'}</button>}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        {q.data && <Pagination page={q.data.meta.page} totalPages={q.data.meta.totalPages} total={q.data.meta.total} onPage={setPage} />}
      </Card>
      {open && <NewAdmin onClose={() => setOpen(false)} />}
    </>
  )
}

function NewAdmin({ onClose }: { onClose: () => void }) {
  const qc = useQueryClient()
  const [f, setF] = useState({ email: '', fullName: '', phone: '', password: '' })
  const [err, setErr] = useState<string | null>(null)
  const m = useMutation({ mutationFn: () => api.post('/users/admins', { ...f, phone: f.phone || undefined }), onSuccess: () => { qc.invalidateQueries({ queryKey: ['users'] }); toast('Administrator created'); onClose() } })
  const submit = (e: FormEvent) => {
    e.preventDefault()
    if (!/^\S+@\S+\.\S+$/.test(f.email)) return setErr('Enter a valid email')
    if (f.fullName.trim().length < 2) return setErr('Name is required')
    if (!PASSWORD_RULE.test(f.password)) return setErr(PASSWORD_HINT)
    setErr(null)
    m.mutate()
  }
  return (
    <Modal open title="Add administrator" onClose={onClose} footer={<><Button variant="secondary" onClick={onClose}>Cancel</Button><Button type="submit" form="admin-form" loading={m.isPending}>Create</Button></>}>
      <form id="admin-form" onSubmit={submit} noValidate className="flex flex-col gap-4">
        {(err || m.isError) && <ErrorBox error={err ?? errorMessage(m.error)} />}
        <Input label="Full name" required value={f.fullName} onChange={(e) => setF({ ...f, fullName: e.target.value })} />
        <Input label="Email" type="email" required value={f.email} onChange={(e) => setF({ ...f, email: e.target.value })} />
        <Input label="Phone" type="tel" value={f.phone} onChange={(e) => setF({ ...f, phone: e.target.value })} />
        <Input label="Initial password" type="password" autoComplete="new-password" required hint={PASSWORD_HINT} value={f.password} onChange={(e) => setF({ ...f, password: e.target.value })} />
      </form>
    </Modal>
  )
}
