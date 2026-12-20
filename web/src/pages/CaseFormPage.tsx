import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect, useState, type FormEvent } from 'react'
import { Check, Lock } from 'lucide-react'
import { Link, useNavigate, useParams } from 'react-router'
import { api, errorMessage } from '../lib/api'
import type { CaseDetail } from '../lib/types'
import { Button, Card, ErrorBox, Input, Loading, Select, Textarea, cx, toast } from '../components/ui'
import { PageHeader } from '../components/Layout'
import { useEngineerOptions } from './CasesPage'
import { ticketPreview, useCompanyOptions } from '../lib/finance'
import { useCaseTypes } from '../lib/caseTypes'
import type { EligibleEngineer } from '../lib/types'

const STEPS = ['Company & applicant', 'Property', 'Assignment', 'Review'] as const
const STEP_FIELDS: (keyof Form)[][] = [
  ['caseTypeId', 'financeCompanyId', 'applicantName', 'financeReference', 'loanReference', 'title', 'referenceNo', 'clientName', 'purpose', 'priority', 'dueDate'],
  ['propertyType', 'addressLine1', 'addressLine2', 'locality', 'city', 'district', 'state', 'pincode', 'ownerName', 'ownerPhone'],
  ['assignedToId', 'instructions'],
  [],
]

const PROPERTY_TYPES = ['Independent House', 'Apartment / Flat', 'Vacant Plot', 'Villa', 'Commercial Building', 'Shop', 'Industrial', 'Agricultural Land', 'Other']
const FIELDS = ['caseTypeId', 'financeCompanyId', 'applicantName', 'financeReference', 'loanReference', 'referenceNo', 'title', 'clientName', 'purpose', 'priority', 'dueDate', 'instructions', 'assignedToId', 'propertyType', 'addressLine1', 'addressLine2', 'locality', 'city', 'district', 'state', 'pincode', 'ownerName', 'ownerPhone'] as const
type Form = Record<(typeof FIELDS)[number], string>
const empty: Form = Object.fromEntries(FIELDS.map((f) => [f, f === 'priority' ? 'NORMAL' : ''])) as Form

export function validateCaseForm(f: Form): Partial<Record<keyof Form, string>> {
  const e: Partial<Record<keyof Form, string>> = {}
  if (f.title.trim().length < 3) e.title = 'Title must be at least 3 characters'
  if (f.referenceNo && !/^[A-Za-z0-9/_-]{3,40}$/.test(f.referenceNo)) e.referenceNo = 'Letters, digits, / _ - (3–40 characters)'
  if (f.pincode && !/^\d{6}$/.test(f.pincode)) e.pincode = 'PIN code must be 6 digits'
  if (f.ownerPhone && !/^\+?[0-9 -]{7,15}$/.test(f.ownerPhone)) e.ownerPhone = 'Invalid phone number'
  if (f.financeCompanyId && (f.applicantName ?? '').trim().length < 2) e.applicantName = 'Applicant name is required for finance company cases'
  return e
}

export function CaseFormPage() {
  const { id } = useParams()
  const editing = !!id
  const nav = useNavigate()
  const qc = useQueryClient()
  const engineers = useEngineerOptions()
  const existing = useQuery({ queryKey: ['case', id], queryFn: () => api.get<CaseDetail>(`/cases/${id}`), enabled: editing })
  const [f, setF] = useState<Form>(empty)
  const [initial, setInitial] = useState<Form>(empty)
  const [errors, setErrors] = useState<Partial<Record<keyof Form, string>>>({})
  const [step, setStep] = useState(0)
  const [autoAssign, setAutoAssign] = useState(false)
  const companies = useCompanyOptions()
  const caseTypes = useCaseTypes()
  const company = companies.data?.find((c) => c.id === f.financeCompanyId)
  // New cases start with the organization's default type (the admin can change it).
  const defaultTypeId = caseTypes.data?.find((t) => t.isDefault && t.isActive)?.id
  const [typeTouched, setTypeTouched] = useState(false)
  if (!editing && !typeTouched && defaultTypeId && !f.caseTypeId) {
    setTypeTouched(true)
    setF((x) => ({ ...x, caseTypeId: defaultTypeId }))
  }
  const eligible = useQuery({
    queryKey: ['eligible-engineers', f.financeCompanyId],
    queryFn: () => api.get<{ engineers: EligibleEngineer[]; recommendedId: string | null }>(`/finance-companies/${f.financeCompanyId}/eligible-engineers`),
    enabled: !editing && !!f.financeCompanyId,
  })

  useEffect(() => {
    const c = existing.data
    if (!c) return
    const p = c.property ?? {}
    const loaded: Form = {
      ...empty,
      caseTypeId: c.caseType?.id ?? '', financeCompanyId: c.financeCompany?.id ?? '', applicantName: c.applicantName ?? '', financeReference: c.financeReference ?? '', loanReference: c.loanReference ?? '',
      referenceNo: c.referenceNo, title: c.title, clientName: c.clientName ?? '', purpose: c.purpose ?? '', priority: c.priority,
      dueDate: c.dueDate?.slice(0, 10) ?? '', instructions: c.instructions ?? '', assignedToId: c.assignedTo?.id ?? '',
      propertyType: p.propertyType ?? '', addressLine1: p.addressLine1 ?? '', addressLine2: p.addressLine2 ?? '', locality: p.locality ?? '',
      city: p.city ?? '', district: p.district ?? '', state: p.state ?? '', pincode: p.pincode ?? '', ownerName: p.ownerName ?? '', ownerPhone: p.ownerPhone ?? '',
    }
    setF(loaded)
    setInitial(loaded)
  }, [existing.data])

  const save = useMutation({
    mutationFn: (body: Record<string, unknown>) => (editing ? api.patch<CaseDetail>(`/cases/${id}`, body) : api.post<CaseDetail>('/cases', body)),
    onSuccess: (c) => {
      qc.invalidateQueries({ queryKey: ['cases'] })
      qc.invalidateQueries({ queryKey: ['case', c.id] })
      qc.invalidateQueries({ queryKey: ['dashboard'] })
      toast(editing ? 'Case updated' : `Case ${c.referenceNo} created`)
      nav(`/cases/${c.id}`)
    },
  })

  const submit = (e: FormEvent) => {
    e.preventDefault()
    const errs = validateCaseForm(f)
    setErrors(errs)
    if (Object.keys(errs).length) return
    if (!editing && step < STEPS.length - 1) {
      // Wizard: validate the fields on this step, then move on.
      const stepErrs = Object.fromEntries(Object.entries(errs).filter(([k]) => STEP_FIELDS[step].includes(k as keyof Form)))
      setErrors(stepErrs)
      if (Object.keys(stepErrs).length === 0) setStep(step + 1)
      return
    }
    if (!editing) {
      const first = STEP_FIELDS.findIndex((fs) => fs.some((k) => errs[k]))
      if (first >= 0) return setStep(first)
    }
    const body: Record<string, unknown> = {}
    for (const k of FIELDS) {
      const v = f[k].trim()
      if (editing) {
        // Send only changed fields so the engineer's on-site edits are not overwritten.
        if (k === 'assignedToId' || k === 'referenceNo' || k === 'financeCompanyId' || v === initial[k].trim()) continue
        if (v === '' && ['dueDate', 'pincode', 'ownerPhone', 'priority', 'propertyType', 'caseTypeId'].includes(k)) continue
        body[k] = v
      } else if (v) body[k] = v
    }
    if (!editing && f.financeCompanyId) delete body.referenceNo // the ticket ID becomes the reference
    if (!editing && autoAssign && !f.assignedToId) body.autoAssign = true
    if (!editing && linkNeeded) body.linkEngineer = true
    if (editing && Object.keys(body).length === 0) return nav(`/cases/${id}`)
    save.mutate(body)
  }

  if (editing && existing.isPending) return <Loading />
  if (editing && existing.isError) return <ErrorBox error={errorMessage(existing.error)} />
  const selectedType = caseTypes.data?.find((t) => t.id === f.caseTypeId)
  const linkedIds = new Set((eligible.data?.engineers ?? []).map((e) => e.id))
  const otherEngineers = f.financeCompanyId && eligible.data ? (engineers.data ?? []).filter((e) => !linkedIds.has(e.value)) : []
  const linkNeeded = !!f.financeCompanyId && !!f.assignedToId && !!eligible.data && !linkedIds.has(f.assignedToId)
  const bind = (k: keyof Form) => ({ value: f[k], error: errors[k], onChange: (e: { target: { value: string } }) => setF((x) => ({ ...x, [k]: e.target.value })) })

  const caseCard = (
    <Card title="Case">
      <div className="grid gap-4">
        <div className="flex flex-col gap-1.5">
          {(caseTypes.data ?? []).some((t) => t.isActive) && (
            <div role="radiogroup" aria-label="Choose case type" className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
              {(caseTypes.data ?? []).filter((t) => t.isActive || t.id === f.caseTypeId).map((t) => {
                const on = f.caseTypeId === t.id
                return (
                  <button key={t.id} type="button" role="radio" aria-checked={on} onClick={() => setF((x) => ({ ...x, caseTypeId: t.id }))}
                    className={cx('flex flex-col gap-1.5 rounded-[8px] p-3.5 text-left transition-colors duration-150', on ? 'border-2 border-primary bg-primary-container/30' : 'border border-line bg-white hover:border-primary')}>
                    <span className="flex items-center justify-between gap-2">
                      <span className="h-3 w-3 rounded-[3px]" style={{ backgroundColor: t.color }} />
                      {on ? <span className="rounded-[4px] bg-primary-container px-2 py-0.5 text-xs font-semibold text-on-primary-container">Selected</span>
                        : t.stages.length ? <span className="font-mono text-[11px] uppercase text-muted">Stage rule</span> : t.isDefault ? <span className="font-mono text-[11px] uppercase text-muted">Default</span> : null}
                    </span>
                    <span className="text-sm font-semibold text-navy">{t.name}</span>
                    {t.description ? <span className="line-clamp-2 text-xs text-muted">{t.description}</span> : t.stages.length ? <span className="text-xs text-muted">{t.stages.length} construction stages{t.requireStage ? ' · stage required' : ''}</span> : null}
                  </button>
                )
              })}
            </div>
          )}
          <div className={(caseTypes.data ?? []).some((t) => t.isActive) ? 'sr-only' : undefined}>
          <Select label="Case type" placeholder={editing && !f.caseTypeId ? 'No case type' : undefined}
            options={(caseTypes.data ?? []).filter((t) => t.isActive || t.id === f.caseTypeId).map((t) => ({ value: t.id, label: `${t.name}${t.isDefault ? ' (default)' : ''}${t.isActive ? '' : ' (inactive)'}` }))} {...bind('caseTypeId')} />
          </div>
          {selectedType?.stages.length ? <p className="text-xs text-muted">The engineer records the construction stage ({selectedType.stages.length} stages){selectedType.requireStage ? '; required before submission' : ''}.</p> : null}
          <Link to="/case-types" className="text-xs font-semibold text-primary hover:underline">Manage case types</Link>
        </div>
        <Input label="Title" required maxLength={200} {...bind('title')} />
        <div className="grid gap-4 sm:grid-cols-2">
          {!f.financeCompanyId && <Input label="Reference no." placeholder="Auto-generated" disabled={editing} maxLength={40} {...bind('referenceNo')} hint={editing ? undefined : 'Leave empty for DPB-YYYY-NNNNN'} />}
          <Select label="Priority" options={['LOW', 'NORMAL', 'HIGH', 'URGENT'].map((p) => ({ value: p, label: p[0] + p.slice(1).toLowerCase() }))} {...bind('priority')} />
          <Input label="Client / bank" maxLength={200} {...bind('clientName')} />
          <Input label="Purpose" maxLength={200} {...bind('purpose')} />
          <Input label="Due date" type="date" {...bind('dueDate')} />
        </div>
      </div>
    </Card>
  )
  const companyCard = (
    <Card title="Finance company & applicant">
      <div className="grid gap-4 sm:grid-cols-2">
        <Select label="Finance company" disabled={editing} placeholder="None (internal case)" options={(companies.data ?? []).filter((c) => c.isActive || c.id === f.financeCompanyId).map((c) => ({ value: c.id, label: `${c.name} (${c.ticketPrefix})` }))}
          {...bind('financeCompanyId')} onChange={(e) => setF((x) => ({ ...x, financeCompanyId: e.target.value, assignedToId: '' }))} />
        <Input label="Applicant name" required={!!f.financeCompanyId} maxLength={150} {...bind('applicantName')} />
        <Input label="Finance company reference" maxLength={100} {...bind('financeReference')} />
        <Input label="Loan reference" maxLength={100} {...bind('loanReference')} />
      </div>
      {company && !editing && (
        <div className="mt-4 flex flex-wrap items-center justify-between gap-3 rounded-[6px] border-l-4 border-primary bg-ochre-container p-3.5">
          <div className="flex flex-wrap items-center gap-3">
            <span className="rounded-[4px] border border-line bg-white px-3 py-1 font-mono text-[13px] text-navy">Ticket ID format: <span>{ticketPreview(company.ticketPrefix, company.ticketFormat, f.applicantName)}</span></span>
            <span className="flex items-center gap-1.5 text-[13px] text-on-ochre-container"><Lock size={15} aria-hidden="true" />The actual number is issued by the server when the case is saved.</span>
          </div>
          <span className="font-mono text-xs uppercase text-on-ochre-container">Sequence locked</span>
        </div>
      )}
    </Card>
  )
  const propertyCard = (
    <Card title="Property & owner">
      <div className="grid gap-4 sm:grid-cols-2">
        <Select label="Property type" options={PROPERTY_TYPES.map((p) => ({ value: p, label: p }))} placeholder="Select…" {...bind('propertyType')} />
        <Input label="Owner name" maxLength={150} {...bind('ownerName')} />
        <div className="sm:col-span-2"><Input label="Address line 1" maxLength={200} {...bind('addressLine1')} /></div>
        <div className="sm:col-span-2"><Input label="Address line 2" maxLength={200} {...bind('addressLine2')} /></div>
        <Input label="Locality" maxLength={100} {...bind('locality')} />
        <Input label="City" maxLength={100} {...bind('city')} />
        <Input label="District" maxLength={100} {...bind('district')} />
        <Input label="State" maxLength={100} {...bind('state')} />
        <Input label="PIN code" inputMode="numeric" maxLength={6} {...bind('pincode')} />
        <Input label="Owner phone" type="tel" maxLength={15} {...bind('ownerPhone')} />
      </div>
    </Card>
  )
  const engineerName = f.assignedToId ? eligible.data?.engineers.find((e) => e.id === f.assignedToId)?.fullName ?? engineers.data?.find((e) => e.value === f.assignedToId)?.label : null
  const assignCard = (
    <Card title="Assignment">
      {f.financeCompanyId ? (
        eligible.isPending ? <Loading /> : eligible.isError ? <ErrorBox error={errorMessage(eligible.error)} /> : (
          <ul className="flex flex-col gap-2" aria-label="Eligible engineers">
            <li><label className="flex items-center gap-3 rounded-[6px] border border-line p-3 text-sm"><input type="radio" name="eng" className="accent-primary" checked={!f.assignedToId && !autoAssign} onChange={() => { setAutoAssign(false); setF((x) => ({ ...x, assignedToId: '' })) }} /> Assign later</label></li>
            {eligible.data.recommendedId && <li><label className="flex items-center gap-3 rounded-[6px] border border-line p-3 text-sm"><input type="radio" name="eng" className="accent-primary" checked={autoAssign && !f.assignedToId} onChange={() => { setAutoAssign(true); setF((x) => ({ ...x, assignedToId: '' })) }} /> Assign automatically to the least-loaded linked engineer</label></li>}
            <li className="pt-1 text-xs font-semibold tracking-wide text-muted">LINKED TO {company?.name.toUpperCase()} ({eligible.data.engineers.length})</li>
            {eligible.data.engineers.length === 0 && <li className="rounded-[6px] border border-dashed border-line p-3 text-sm text-muted">No engineers are linked to {company?.name} yet. Choose one below to link and assign, or create the case unassigned.</li>}
            {eligible.data.engineers.map((e) => (
              <li key={e.id}>
                <label className={cx('flex items-center gap-3 rounded-[6px] border p-3 text-sm', f.assignedToId === e.id ? 'border-primary bg-primary-container/40' : 'border-line bg-white', !e.isActive && 'opacity-60')}>
                  <input type="radio" name="eng" className="accent-primary" disabled={!e.isActive} checked={f.assignedToId === e.id} onChange={() => { setAutoAssign(false); setF((x) => ({ ...x, assignedToId: e.id })) }} />
                  <span className="flex-1">{e.fullName}{e.engineerProfile?.region ? ` (${e.engineerProfile.region})` : ''} {e.recommended && <span className="ml-1 rounded-[4px] bg-ochre-container px-2 text-xs font-semibold text-on-ochre-container">Recommended</span>}</span>
                  <span className="font-mono text-xs text-muted">{e.activeCases} active · {e.activeCasesForCompany} for this company</span>
                </label>
              </li>
            ))}
            {otherEngineers.length > 0 && <li className="pt-1 text-xs font-semibold tracking-wide text-muted">OTHER ENGINEERS (WILL BE LINKED TO {company?.name.toUpperCase()})</li>}
            {otherEngineers.map((e) => (
              <li key={e.value}>
                <label className={cx('flex items-center gap-3 rounded-[6px] border p-3 text-sm', f.assignedToId === e.value ? 'border-primary bg-primary-container/50' : 'border-line')}>
                  <input type="radio" name="eng" className="accent-primary" checked={f.assignedToId === e.value} onChange={() => { setAutoAssign(false); setF((x) => ({ ...x, assignedToId: e.value })) }} />
                  <span className="flex-1">{e.label}</span>
                  <span className="rounded-[4px] bg-neutral-container px-2 text-xs font-semibold text-on-neutral-container">Not linked</span>
                </label>
              </li>
            ))}
            {linkNeeded && <li role="status" className="rounded-[6px] bg-warning-container p-3 text-sm text-on-warning-container">This engineer will be linked to {company?.name} when the case is created (recorded in the audit log).</li>}
          </ul>
        )
      ) : (
        <Select label="Assign to engineer" options={engineers.data ?? []} placeholder="Assign later" {...bind('assignedToId')} />
      )}
      <div className="mt-4"><Textarea label="Instructions for the engineer" maxLength={2000} {...bind('instructions')} /></div>
    </Card>
  )
  const review = (
    <Card title="Review">
      <dl className="grid gap-x-6 gap-y-2 text-sm sm:grid-cols-2">
        {([
          ['Case type', selectedType?.name ?? 'None'], ['Finance company', company?.name ?? 'None'], ['Applicant', f.applicantName], ['Ticket / reference', company ? ticketPreview(company.ticketPrefix, company.ticketFormat, f.applicantName).replace(/\d{6}$/, '…') : f.referenceNo || 'Auto-generated'],
          ['Title', f.title], ['Priority', f.priority], ['Due', f.dueDate], ['Property type', f.propertyType],
          ['Address', [f.addressLine1, f.addressLine2, f.locality, f.city, f.district, f.state, f.pincode].filter(Boolean).join(', ')], ['Owner', f.ownerName],
          ['Engineer', engineerName ?? (autoAssign ? 'Automatic (least loaded)' : 'Assign later')],
        ] as [string, string][]).map(([k, v]) => <div key={k}><dt className="text-xs text-muted">{k}</dt><dd>{v || '—'}</dd></div>)}
      </dl>
    </Card>
  )

  return (
    <form onSubmit={submit} noValidate>
      <PageHeader title={editing ? `Edit ${existing.data?.referenceNo}` : 'New case'} subtitle="Property details captured here are a starting point; the engineer completes them on site." />
      {save.isError && <div className="mb-4"><ErrorBox error={errorMessage(save.error)} /></div>}
      {editing ? (
        <div className="grid gap-6 lg:grid-cols-2">
          {caseCard}
          {propertyCard}
          {companyCard}
          <Card title="Instructions"><Textarea label="Instructions for the engineer" maxLength={2000} {...bind('instructions')} /></Card>
        </div>
      ) : (
        <>
          <ol className="mb-6 flex flex-wrap items-center gap-2 rounded-[8px] border border-line bg-surface-low px-5 py-4" aria-label="Steps">
            {STEPS.map((label, i) => (
              <li key={label} className="flex flex-1 items-center gap-2">
                <button type="button" disabled={i > step} onClick={() => setStep(i)} aria-current={i === step ? 'step' : undefined} className="flex items-center gap-2.5 whitespace-nowrap disabled:cursor-default">
                  <span className={cx('flex h-7 w-7 items-center justify-center rounded-full font-mono text-xs', i === step ? 'bg-primary text-white' : i < step ? 'bg-espresso text-white' : 'border border-line bg-white text-muted')}>{i < step ? <Check size={14} aria-hidden="true" /> : i + 1}</span>
                  <span className={cx('text-[13px]', i === step ? 'font-semibold text-navy' : 'text-muted')}>{i + 1}. {label}</span>
                </button>
                {i < STEPS.length - 1 && <span aria-hidden="true" className="mx-2 hidden h-px flex-1 bg-line sm:block" />}
              </li>
            ))}
          </ol>
          <div className="grid gap-6 lg:grid-cols-2">
            {step === 0 && <>{companyCard}{caseCard}</>}
            {step === 1 && <div className="lg:col-span-2">{propertyCard}</div>}
            {step === 2 && <div className="lg:col-span-2">{assignCard}</div>}
            {step === 3 && <div className="lg:col-span-2">{review}</div>}
          </div>
        </>
      )}
      <div className="mt-6 flex justify-end gap-2 rounded-[8px] border border-line bg-surface-low px-5 py-3">
        <Link to={editing ? `/cases/${id}` : '/cases'} className="inline-flex h-10 items-center rounded-[6px] border border-line bg-white px-4 text-[13px] font-semibold text-navy hover:bg-surface-low">Cancel</Link>
        {!editing && step > 0 && <Button type="button" variant="secondary" onClick={() => setStep(step - 1)}>Back</Button>}
        <Button type="submit" loading={save.isPending}>{editing ? 'Save changes' : step < STEPS.length - 1 ? 'Next' : 'Create case'}</Button>
      </div>
    </form>
  )
}
