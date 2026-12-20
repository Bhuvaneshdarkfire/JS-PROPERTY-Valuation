import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useState } from 'react'
import { api, errorMessage } from '../lib/api'
import { photoCategories, useConfig } from '../lib/config'
import type { Engineer, FinanceCompany, Paginated, PrefixCheck } from '../lib/types'
import { useCompanyOptions } from '../lib/finance'
import { Badge, Button, Card, EmptyState, ErrorBox, Input, Loading, Modal, Pagination, Select, Textarea, cx, toast } from '../components/ui'
import { PageHeader } from '../components/Layout'
import { Lock } from 'lucide-react'

const FIELDS = ['name', 'ticketPrefix', 'ticketFormat', 'displayName', 'code', 'branchName', 'contactPerson', 'email', 'phone', 'address', 'notes'] as const
type Form = Record<(typeof FIELDS)[number], string>
const empty: Form = { ...(Object.fromEntries(FIELDS.map((f) => [f, ''])) as Form), ticketFormat: 'NAME_SEQ' }

export function validateCompany(f: Form): Partial<Record<keyof Form, string>> {
  const e: Partial<Record<keyof Form, string>> = {}
  if (f.name.trim().length < 2) e.name = 'Name must be at least 2 characters'
  if (!/^[A-Z][A-Z0-9]{1,3}$/.test(f.ticketPrefix.trim().toUpperCase())) e.ticketPrefix = '2–4 letters or digits, starting with a letter'
  if (f.email && !/^\S+@\S+\.\S+$/.test(f.email)) e.email = 'Invalid email'
  if (f.phone && !/^\+?[0-9 -]{7,15}$/.test(f.phone)) e.phone = 'Invalid phone number'
  if (f.code && !/^[A-Za-z0-9_-]{1,20}$/.test(f.code)) e.code = 'Letters, digits, _ and - (max 20)'
  return e
}

export function FinanceCompaniesPage() {
  const [page, setPage] = useState(1)
  const [search, setSearch] = useState('')
  const [edit, setEdit] = useState<FinanceCompany | 'new' | null>(null)
  const [mapFor, setMapFor] = useState<FinanceCompany | null>(null)
  const q = useQuery({
    queryKey: ['finance-companies', page, search],
    queryFn: () => api.get<Paginated<FinanceCompany>>('/finance-companies', { page, limit: 20, search: search || undefined }),
    placeholderData: keepPreviousData,
  })
  return (
    <>
      <PageHeader title="Finance companies" subtitle="Clients, ticket prefixes and the engineers who handle their cases" actions={<Button onClick={() => setEdit('new')}>Add finance company</Button>} />
      <Card padded={false}>
        <div className="border-b border-line p-4 sm:w-80"><Input label="Search" placeholder="Name, prefix, code…" value={search} onChange={(e) => { setSearch(e.target.value); setPage(1) }} /></div>
        {q.isPending ? <Loading /> : q.isError ? <div className="p-4"><ErrorBox error={errorMessage(q.error)} onRetry={() => q.refetch()} /></div> : q.data.data.length === 0 ? (
          <EmptyState title="No finance companies" message="Add the finance companies you receive valuation work from. None are created automatically." />
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-left text-sm">
              <thead className="border-b border-line bg-surface-low text-xs uppercase tracking-wide text-navy">
                <tr><th className="px-4 py-3">Company</th><th className="px-4 py-3">Prefix</th><th className="px-4 py-3">Tickets issued</th><th className="px-4 py-3">Open cases</th><th className="px-4 py-3">Engineers</th><th className="px-4 py-3">Status</th><th className="px-4 py-3" /></tr>
              </thead>
              <tbody className="divide-y divide-line">
                {q.data.data.map((c) => (
                  <tr key={c.id}>
                    <td className="px-4 py-3"><p className="font-medium">{c.name}</p><p className="text-xs text-muted">{[c.branchName, c.contactPerson].filter(Boolean).join(' · ')}</p></td>
                    <td className="px-4 py-3"><span className="inline-flex items-center gap-1 rounded-[4px] border border-line bg-surface-low px-2 py-0.5 font-mono text-[13px] text-navy">{c.ticketPrefix}{c.lastTicketNo > 0 && <Lock size={12} className="text-muted" aria-label="Locked: tickets already issued" />}</span></td>
                    <td className="px-4 py-3 tabular-nums">{c.lastTicketNo}</td>
                    <td className="px-4 py-3 tabular-nums">{c.openCases ?? 0}</td>
                    <td className="px-4 py-3 tabular-nums">{c._count?.engineers ?? 0}</td>
                    <td className="px-4 py-3">{c.isActive ? <Badge tone="green">Active</Badge> : <Badge>Inactive</Badge>}</td>
                    <td className="px-4 py-3 whitespace-nowrap text-right">
                      <Button variant="ghost" onClick={() => setMapFor(c)}>Engineers</Button>
                      <Button variant="ghost" onClick={() => setEdit(c)}>Edit</Button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        {q.data && <Pagination page={q.data.meta.page} totalPages={q.data.meta.totalPages} total={q.data.meta.total} onPage={setPage} />}
      </Card>
      <PhotoRequirements />
      {edit && <CompanyModal company={edit === 'new' ? null : edit} onClose={() => setEdit(null)} />}
      {mapFor && <EngineerMapping company={mapFor} onClose={() => setMapFor(null)} />}
    </>
  )
}

export function CompanyModal({ company, onClose }: { company: FinanceCompany | null; onClose: () => void }) {
  const qc = useQueryClient()
  const [f, setF] = useState<Form>(company ? (Object.fromEntries(FIELDS.map((k) => [k, String(company[k] ?? '')])) as Form) : empty)
  const [active, setActive] = useState(company?.isActive ?? true)
  const [errors, setErrors] = useState<Partial<Record<keyof Form, string>>>({})
  const [touchedPrefix, setTouchedPrefix] = useState(!!company)
  const locked = (company?.lastTicketNo ?? 0) > 0
  const [check, setCheck] = useState<PrefixCheck | null>(null)

  // Suggest a prefix from the name and check availability on the server (debounced).
  useEffect(() => {
    if (f.name.trim().length < 1 || locked) return
    const t = setTimeout(async () => {
      try {
        const r = await api.get<PrefixCheck>('/finance-companies/suggest-prefix', { name: f.name.trim(), prefix: touchedPrefix && f.ticketPrefix ? f.ticketPrefix : undefined, excludeId: company?.id })
        setCheck(r)
        if (!touchedPrefix) setF((x) => ({ ...x, ticketPrefix: r.suggested }))
      } catch { setCheck(null) }
    }, 350)
    return () => clearTimeout(t)
  }, [f.name, f.ticketPrefix, touchedPrefix, locked, company?.id])

  const save = useMutation({
    mutationFn: (body: Record<string, unknown>) => (company ? api.patch(`/finance-companies/${company.id}`, body) : api.post('/finance-companies', body)),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ['finance-companies'] })
      toast(company ? 'Finance company updated' : 'Finance company added')
      onClose()
    },
  })
  const submit = () => {
    const errs = validateCompany(f)
    if (check && !check.available && !locked) errs.ticketPrefix = check.message ?? 'Prefix is not available'
    setErrors(errs)
    if (Object.keys(errs).length) return
    const body: Record<string, unknown> = { isActive: active }
    for (const k of FIELDS) {
      const v = f[k].trim()
      if (k === 'ticketPrefix' && locked) continue
      if (v || company) body[k] = k === 'ticketPrefix' || k === 'code' ? v.toUpperCase() : v || undefined
    }
    save.mutate(body)
  }
  const bind = (k: keyof Form) => ({ value: f[k], error: errors[k], onChange: (e: { target: { value: string } }) => setF((x) => ({ ...x, [k]: e.target.value })) })
  return (
    <Modal open wide title={company ? `Edit ${company.name}` : 'Add finance company'} onClose={onClose}
      footer={<><Button variant="secondary" onClick={onClose}>Cancel</Button><Button loading={save.isPending} onClick={submit}>Save</Button></>}>
      {save.isError && <div className="mb-3"><ErrorBox error={errorMessage(save.error)} /></div>}
      <div className="grid gap-4 sm:grid-cols-2">
        <Input label="Company name" required maxLength={150} {...bind('name')} />
        <div>
          <Input label="Ticket prefix" required maxLength={4} disabled={locked} {...bind('ticketPrefix')}
            onChange={(e) => { setTouchedPrefix(true); setF((x) => ({ ...x, ticketPrefix: e.target.value.toUpperCase() })) }}
            hint={locked ? 'Locked: ticket IDs have already been issued with this prefix' : check?.available ? `${check.prefix} is available` : undefined} />
          {!locked && check && !check.available && (
            <p className="mt-1 text-xs text-danger">{check.message} <button type="button" className="font-semibold text-teal underline" onClick={() => { setTouchedPrefix(true); setF((x) => ({ ...x, ticketPrefix: check.alternative })) }}>Use {check.alternative}</button></p>
          )}
        </div>
        <Select label="Ticket format" options={[{ value: 'NAME_SEQ', label: 'Prefix-Applicant-000001' }, { value: 'SEQ_ONLY', label: 'Prefix-000001' }]} {...bind('ticketFormat')} />
        <Input label="Display name" maxLength={150} {...bind('displayName')} />
        <Input label="Internal code" maxLength={20} {...bind('code')} />
        <Input label="Branch" maxLength={150} {...bind('branchName')} />
        <Input label="Contact person" maxLength={150} {...bind('contactPerson')} />
        <Input label="Email" type="email" maxLength={200} {...bind('email')} />
        <Input label="Phone" type="tel" maxLength={15} {...bind('phone')} />
        <div className="sm:col-span-2"><Input label="Address" maxLength={500} {...bind('address')} /></div>
        <div className="sm:col-span-2"><Textarea label="Notes" maxLength={2000} {...bind('notes')} /></div>
        <label className="flex items-center gap-2 text-sm"><input type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} /> Active (inactive companies cannot receive new cases)</label>
      </div>
    </Modal>
  )
}

function EngineerMapping({ company, onClose }: { company: FinanceCompany; onClose: () => void }) {
  const qc = useQueryClient()
  const detail = useQuery({ queryKey: ['finance-company', company.id], queryFn: () => api.get<FinanceCompany>(`/finance-companies/${company.id}`) })
  const all = useQuery({ queryKey: ['engineers', 'all'], queryFn: () => api.get<Paginated<Engineer>>('/engineers', { limit: 100, order: 'asc' }) })
  const [sel, setSel] = useState<Set<string> | null>(null)
  const chosen = sel ?? new Set(detail.data?.engineers?.map((e) => e.id) ?? [])
  const save = useMutation({
    mutationFn: () => api.put(`/finance-companies/${company.id}/engineers`, { engineerIds: [...chosen] }),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ['finance-companies'] })
      qc.invalidateQueries({ queryKey: ['finance-company', company.id] })
      toast('Engineer mapping saved')
      onClose()
    },
  })
  return (
    <Modal open title={`Engineers for ${company.name}`} onClose={onClose}
      footer={<><Button variant="secondary" onClick={onClose}>Cancel</Button><Button loading={save.isPending} disabled={!detail.data} onClick={() => save.mutate()}>Save</Button></>}>
      <p className="mb-3 text-sm text-muted">Only these engineers can be assigned this company's cases. Mapping never gives access to cases assigned to other engineers.</p>
      {save.isError && <div className="mb-3"><ErrorBox error={errorMessage(save.error)} /></div>}
      {detail.isPending || all.isPending ? <Loading /> : all.isError ? <ErrorBox error={errorMessage(all.error)} /> : (
        <ul className="max-h-80 divide-y divide-line overflow-y-auto">
          {all.data.data.map((e) => (
            <li key={e.id}>
              <label className={cx('flex items-center gap-3 py-2 text-sm', !e.isActive && 'text-muted')}>
                <input type="checkbox" checked={chosen.has(e.id)} onChange={(ev) => { const n = new Set(chosen); if (ev.target.checked) n.add(e.id); else n.delete(e.id); setSel(n) }} />
                <span className="flex-1">{e.fullName}{e.engineerProfile?.region ? ` (${e.engineerProfile.region})` : ''}</span>
                {!e.isActive && <Badge>Inactive</Badge>}
              </label>
            </li>
          ))}
        </ul>
      )}
    </Modal>
  )
}

interface Requirement { id: string; financeCompanyId?: string | null; propertyType?: string | null; categoryId: string; minCount: number; isActive: boolean; financeCompany?: { name: string } | null }

function PhotoRequirements() {
  const qc = useQueryClient()
  const cfg = useConfig()
  const companies = useCompanyOptions()
  const q = useQuery({ queryKey: ['photo-requirements'], queryFn: () => api.get<Requirement[]>('/photo-requirements') })
  const [form, setForm] = useState({ financeCompanyId: '', propertyType: '', categoryId: '', minCount: '1' })
  const cats = photoCategories(cfg.data)
  const catLabel = (id: string) => cats.find((c) => c.id === id)?.label ?? id
  const done = () => qc.invalidateQueries({ queryKey: ['photo-requirements'] })
  const add = useMutation({
    mutationFn: () => api.post('/photo-requirements', { financeCompanyId: form.financeCompanyId || undefined, propertyType: form.propertyType || undefined, categoryId: form.categoryId, minCount: Number(form.minCount) }),
    onSuccess: () => { done(); toast('Requirement added'); setForm((f) => ({ ...f, categoryId: '' })) },
    onError: (e) => toast(errorMessage(e), true),
  })
  const toggle = useMutation({ mutationFn: (r: Requirement) => api.patch(`/photo-requirements/${r.id}`, { isActive: !r.isActive }), onSuccess: done, onError: (e) => toast(errorMessage(e), true) })
  const rows = Array.isArray(q.data) ? q.data : []
  return (
    <Card title="Photo requirements" className="mt-6">
      <p className="mb-3 text-sm text-muted">Optional extra photo categories required before submission. They apply only to cases created after the rule is added; the default one-photo rule is unchanged otherwise.</p>
      <div className="grid gap-3 sm:grid-cols-5">
        <Select label="Finance company" value={form.financeCompanyId} onChange={(e) => setForm({ ...form, financeCompanyId: e.target.value })} placeholder="All companies" options={(companies.data ?? []).map((c) => ({ value: c.id, label: c.name }))} />
        <Select label="Property type" value={form.propertyType} onChange={(e) => setForm({ ...form, propertyType: e.target.value })} placeholder="All types" options={(cfg.data?.propertyTypes ?? []).map((p) => ({ value: p, label: p }))} />
        <Select label="Category" value={form.categoryId} onChange={(e) => setForm({ ...form, categoryId: e.target.value })} placeholder="Select…" options={cats.map((c) => ({ value: c.id, label: c.label }))} />
        <Input label="Minimum photos" type="number" min={1} max={50} value={form.minCount} onChange={(e) => setForm({ ...form, minCount: e.target.value })} />
        <div className="flex items-end"><Button disabled={!form.categoryId} loading={add.isPending} onClick={() => add.mutate()}>Add requirement</Button></div>
      </div>
      {q.isError ? <div className="mt-3"><ErrorBox error={errorMessage(q.error)} /></div> : rows.length === 0 ? <p className="mt-4 text-sm text-muted">No additional requirements. Cases need at least one photo.</p> : (
        <table className="mt-4 w-full text-left text-sm">
          <thead className="text-xs uppercase text-muted"><tr><th className="py-2">Company</th><th>Property type</th><th>Category</th><th>Minimum</th><th>Status</th><th /></tr></thead>
          <tbody className="divide-y divide-line">
            {rows.map((r) => (
              <tr key={r.id}>
                <td className="py-2">{r.financeCompany?.name ?? companies.data?.find((c) => c.id === r.financeCompanyId)?.name ?? 'All companies'}</td>
                <td>{r.propertyType ?? 'All types'}</td><td>{catLabel(r.categoryId)}</td><td className="tabular-nums">{r.minCount}</td>
                <td>{r.isActive ? <Badge tone="green">Active</Badge> : <Badge>Off</Badge>}</td>
                <td className="text-right"><Button variant="ghost" onClick={() => toggle.mutate(r)}>{r.isActive ? 'Disable' : 'Enable'}</Button></td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </Card>
  )
}
