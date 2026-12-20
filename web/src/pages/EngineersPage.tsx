import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useState, type FormEvent } from 'react'
import { Link } from 'react-router'
import { api, errorMessage } from '../lib/api'
import { fmtDate, fmtDateTime, PASSWORD_HINT, PASSWORD_RULE } from '../lib/format'
import type { Engineer, Paginated } from '../lib/types'
import { Badge, Button, Card, EmptyState, ErrorBox, Input, Loading, Modal, Pagination, Select, toast } from '../components/ui'
import { PageHeader } from '../components/Layout'

type Form = { email: string; fullName: string; phone: string; password: string; employeeCode: string; designation: string; qualification: string; licenseNumber: string; region: string; address: string; joinedOn: string }
const blank: Form = { email: '', fullName: '', phone: '', password: '', employeeCode: '', designation: '', qualification: '', licenseNumber: '', region: '', address: '', joinedOn: '' }

export function validateEngineer(f: Form, creating: boolean): Partial<Record<keyof Form, string>> {
  const e: Partial<Record<keyof Form, string>> = {}
  if (creating && !/^\S+@\S+\.\S+$/.test(f.email.trim())) e.email = 'Enter a valid email'
  if (f.fullName.trim().length < 2) e.fullName = 'Name is required'
  if (f.phone && !/^\+?[0-9 -]{7,15}$/.test(f.phone)) e.phone = 'Invalid phone number'
  if (creating && !PASSWORD_RULE.test(f.password)) e.password = PASSWORD_HINT
  if (!/^[A-Za-z0-9-]{2,30}$/.test(f.employeeCode)) e.employeeCode = 'Letters, digits and - (2–30 characters)'
  return e
}

export function EngineersPage() {
  const [page, setPage] = useState(1)
  const [search, setSearch] = useState('')
  const [status, setStatus] = useState('true')
  const [editing, setEditing] = useState<Engineer | 'new' | null>(null)
  const [pwFor, setPwFor] = useState<Engineer | null>(null)
  const qc = useQueryClient()
  const q = useQuery({
    queryKey: ['engineers', { page, search, status }],
    queryFn: () => api.get<Paginated<Engineer>>('/engineers', { page, limit: 20, search: search || undefined, isActive: status || undefined, order: 'asc' }),
    placeholderData: keepPreviousData,
  })
  const toggle = useMutation({
    mutationFn: (e: Engineer) => api.patch(`/engineers/${e.id}`, { isActive: !e.isActive }),
    onSuccess: (_, e) => { qc.invalidateQueries({ queryKey: ['engineers'] }); toast(e.isActive ? `${e.fullName} deactivated; their sessions were signed out` : `${e.fullName} reactivated`) },
    onError: (e) => toast(errorMessage(e), true),
  })

  return (
    <>
      <PageHeader title="Engineers" subtitle="Field engineers who use the mobile app" actions={<Button onClick={() => setEditing('new')}>Add engineer</Button>} />
      <Card padded={false}>
        <div className="grid gap-3 border-b border-line p-4 sm:grid-cols-3">
          <Input label="Search" placeholder="Name, email, employee code…" value={search} onChange={(e) => { setSearch(e.target.value); setPage(1) }} />
          <Select label="Status" value={status} onChange={(e) => { setStatus(e.target.value); setPage(1) }} options={[{ value: 'true', label: 'Active' }, { value: 'false', label: 'Inactive' }]} placeholder="All" />
        </div>
        {q.isPending ? <Loading /> : q.isError ? <div className="p-4"><ErrorBox error={errorMessage(q.error)} onRetry={() => q.refetch()} /></div> : q.data.data.length === 0 ? (
          <EmptyState title="No engineers found" action={<Button onClick={() => setEditing('new')}>Add engineer</Button>} />
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-left text-sm">
              <thead className="border-b border-line bg-surface-low text-xs uppercase tracking-wide text-navy">
                <tr>{['Engineer', 'Code', 'Region', 'Phone', 'Last sign-in', 'Status', ''].map((h) => <th key={h} className="px-4 py-3 font-semibold">{h}</th>)}</tr>
              </thead>
              <tbody className="divide-y divide-line">
                {q.data.data.map((e) => (
                  <tr key={e.id}>
                    <td className="px-4 py-3"><p className="font-medium">{e.fullName}</p><p className="text-xs text-muted">{e.email}</p></td>
                    <td className="px-4 py-3">{e.engineerProfile?.employeeCode ?? '—'}</td>
                    <td className="px-4 py-3">{e.engineerProfile?.region ?? '—'}</td>
                    <td className="px-4 py-3">{e.phone ?? '—'}</td>
                    <td className="px-4 py-3 whitespace-nowrap">{fmtDateTime(e.lastLoginAt)}</td>
                    <td className="px-4 py-3">{e.isActive ? <Badge tone="green">Active</Badge> : <Badge>Inactive</Badge>}</td>
                    <td className="px-4 py-3">
                      <div className="flex justify-end gap-1">
                        <Link to={`/cases?assignedToId=${e.id}`} className="rounded px-2 py-1 text-xs font-semibold text-teal hover:bg-slate-100">Cases</Link>
                        <button className="rounded px-2 py-1 text-xs font-semibold text-navy hover:bg-slate-100" onClick={() => setEditing(e)}>Edit</button>
                        <button className="rounded px-2 py-1 text-xs font-semibold text-navy hover:bg-slate-100" onClick={() => setPwFor(e)}>Set password</button>
                        <button className="rounded px-2 py-1 text-xs font-semibold text-danger hover:bg-red-50" onClick={() => { if (confirm(`${e.isActive ? 'Deactivate' : 'Reactivate'} ${e.fullName}?`)) toggle.mutate(e) }}>{e.isActive ? 'Deactivate' : 'Activate'}</button>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        {q.data && <Pagination page={q.data.meta.page} totalPages={q.data.meta.totalPages} total={q.data.meta.total} onPage={setPage} />}
      </Card>
      {editing && <EngineerModal engineer={editing === 'new' ? null : editing} onClose={() => setEditing(null)} />}
      {pwFor && <PasswordModal engineer={pwFor} onClose={() => setPwFor(null)} />}
    </>
  )
}

function EngineerModal({ engineer, onClose }: { engineer: Engineer | null; onClose: () => void }) {
  const qc = useQueryClient()
  const creating = !engineer
  const p = engineer?.engineerProfile
  const [f, setF] = useState<Form>(engineer ? {
    ...blank, email: engineer.email, fullName: engineer.fullName, phone: engineer.phone ?? '', employeeCode: p?.employeeCode ?? '', designation: p?.designation ?? '',
    qualification: p?.qualification ?? '', licenseNumber: p?.licenseNumber ?? '', region: p?.region ?? '', address: p?.address ?? '', joinedOn: p?.joinedOn?.slice(0, 10) ?? '',
  } : blank)
  const [errors, setErrors] = useState<Partial<Record<keyof Form, string>>>({})
  const save = useMutation({
    mutationFn: (body: Record<string, string>) => (creating ? api.post('/engineers', body) : api.patch(`/engineers/${engineer!.id}`, body)),
    onSuccess: () => { qc.invalidateQueries({ queryKey: ['engineers'] }); toast(creating ? 'Engineer created' : 'Engineer updated'); onClose() },
  })
  const submit = (e: FormEvent) => {
    e.preventDefault()
    const errs = validateEngineer(f, creating)
    setErrors(errs)
    if (Object.keys(errs).length) return
    const body: Record<string, string> = {}
    for (const [k, v] of Object.entries(f)) {
      if (!creating && (k === 'email' || k === 'password')) continue
      if (v.trim()) body[k] = v.trim()
    }
    save.mutate(body)
  }
  const bind = (k: keyof Form) => ({ value: f[k], error: errors[k], onChange: (e: { target: { value: string } }) => setF((x) => ({ ...x, [k]: e.target.value })) })
  return (
    <Modal open wide title={creating ? 'Add engineer' : `Edit ${engineer!.fullName}`} onClose={onClose}
      footer={<><Button variant="secondary" onClick={onClose}>Cancel</Button><Button type="submit" form="engineer-form" loading={save.isPending}>{creating ? 'Create' : 'Save'}</Button></>}>
      <form id="engineer-form" onSubmit={submit} noValidate className="grid gap-4 sm:grid-cols-2">
        {save.isError && <div className="sm:col-span-2"><ErrorBox error={errorMessage(save.error)} /></div>}
        <Input label="Full name" required maxLength={120} {...bind('fullName')} />
        <Input label="Email (sign-in)" type="email" required disabled={!creating} maxLength={254} {...bind('email')} />
        {creating && <Input label="Initial password" type="password" autoComplete="new-password" required hint={PASSWORD_HINT} {...bind('password')} />}
        <Input label="Phone" type="tel" maxLength={15} {...bind('phone')} />
        <Input label="Employee code" required maxLength={30} {...bind('employeeCode')} />
        <Input label="Designation" maxLength={100} {...bind('designation')} />
        <Input label="Qualification" maxLength={150} {...bind('qualification')} />
        <Input label="Licence / registration no." maxLength={60} {...bind('licenseNumber')} />
        <Input label="Region" maxLength={100} {...bind('region')} />
        <Input label="Joined on" type="date" {...bind('joinedOn')} />
        <div className="sm:col-span-2"><Input label="Address" maxLength={300} {...bind('address')} /></div>
      </form>
    </Modal>
  )
}

function PasswordModal({ engineer, onClose }: { engineer: Engineer; onClose: () => void }) {
  const [pw, setPw] = useState('')
  const m = useMutation({ mutationFn: () => api.post(`/engineers/${engineer.id}/password`, { password: pw }), onSuccess: () => { toast('Password set; existing sessions were signed out'); onClose() } })
  return (
    <Modal open title={`Set password for ${engineer.fullName}`} onClose={onClose}
      footer={<><Button variant="secondary" onClick={onClose}>Cancel</Button><Button loading={m.isPending} disabled={!PASSWORD_RULE.test(pw)} onClick={() => m.mutate()}>Set password</Button></>}>
      <div className="flex flex-col gap-4">
        {m.isError && <ErrorBox error={errorMessage(m.error)} />}
        <Input label="New password" type="password" autoComplete="new-password" value={pw} onChange={(e) => setPw(e.target.value)} hint={PASSWORD_HINT} error={pw && !PASSWORD_RULE.test(pw) ? 'Does not meet the rules' : null} />
        <p className="text-xs text-muted">Share it with the engineer through a secure channel. Joined {fmtDate(engineer.engineerProfile?.joinedOn)}.</p>
      </div>
    </Modal>
  )
}
