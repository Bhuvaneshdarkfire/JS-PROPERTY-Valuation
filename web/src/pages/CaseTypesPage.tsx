import { useMutation, useQueryClient } from '@tanstack/react-query'
import { ArrowDown, ArrowUp, Plus, Star, Trash2, X } from 'lucide-react'
import { useState } from 'react'
import { Link } from 'react-router'
import { api, errorMessage } from '../lib/api'
import { useCaseTypes } from '../lib/caseTypes'
import type { CaseType } from '../lib/types'
import { PageHeader } from '../components/Layout'
import { CaseTypeBadge } from '../components/CaseTypeBadge'
import { Badge, Button, Card, EmptyState, ErrorBox, Input, Loading, Modal, Textarea, cx, toast } from '../components/ui'

const SWATCHES = ['#1C1917', '#B84A27', '#C98A2E', '#4D6B3C', '#B91C1C', '#8A5B14', '#7A2D15', '#78716C']

export function CaseTypesPage() {
  const q = useCaseTypes()
  const [edit, setEdit] = useState<CaseType | 'new' | null>(null)
  const qc = useQueryClient()
  const remove = useMutation({
    mutationFn: (id: string) => api.delete(`/case-types/${id}`),
    onSuccess: () => { toast('Case type deleted'); qc.invalidateQueries({ queryKey: ['case-types'] }) },
    onError: (e) => toast(errorMessage(e), true),
  })
  const move = useMutation({
    // Swap display order with the neighbour.
    mutationFn: async ({ a, b }: { a: CaseType; b: CaseType }) => {
      await api.patch(`/case-types/${a.id}`, { sortOrder: b.sortOrder === a.sortOrder ? a.sortOrder + 1 : b.sortOrder })
      await api.patch(`/case-types/${b.id}`, { sortOrder: a.sortOrder })
    },
    onSettled: () => qc.invalidateQueries({ queryKey: ['case-types'] }),
    onError: (e) => toast(errorMessage(e), true),
  })
  const rows = q.data ?? []

  return (
    <>
      <PageHeader title="Case Types" subtitle="Define the kinds of valuation cases (e.g. Normal Case, Stage Case). Engineers see the type and its construction stages in the mobile app."
        actions={<Button onClick={() => setEdit('new')}><Plus size={18} aria-hidden="true" />New case type</Button>} />
      <Card padded={false}>
        {q.isPending ? <Loading /> : q.isError ? <div className="p-4"><ErrorBox error={errorMessage(q.error)} onRetry={() => q.refetch()} /></div> : rows.length === 0 ? (
          <EmptyState title="No case types yet" message="Create a case type to classify new cases." action={<Button onClick={() => setEdit('new')}>New case type</Button>} />
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-left text-sm">
              <thead className="border-b border-line bg-surface-low text-xs uppercase tracking-wide text-navy">
                <tr><th className="px-4 py-3 font-semibold">Order</th><th className="px-4 py-3 font-semibold">Case type</th><th className="px-4 py-3 font-semibold">Construction stages</th><th className="px-4 py-3 text-right font-semibold">Cases</th><th className="px-4 py-3 font-semibold">Status</th><th className="px-4 py-3 text-right font-semibold"><span className="sr-only">Actions</span></th></tr>
              </thead>
              <tbody className="divide-y divide-line">
                {rows.map((t, i) => (
                  <tr key={t.id} className={cx(!t.isActive && 'opacity-60')}>
                    <td className="px-4 py-3">
                      <div className="flex gap-1">
                        <button type="button" aria-label={`Move ${t.name} up`} disabled={i === 0 || move.isPending} onClick={() => move.mutate({ a: t, b: rows[i - 1]! })} className="rounded-[8px] p-1.5 text-muted hover:bg-surface-low disabled:opacity-30"><ArrowUp size={16} /></button>
                        <button type="button" aria-label={`Move ${t.name} down`} disabled={i === rows.length - 1 || move.isPending} onClick={() => move.mutate({ a: t, b: rows[i + 1]! })} className="rounded-[8px] p-1.5 text-muted hover:bg-surface-low disabled:opacity-30"><ArrowDown size={16} /></button>
                      </div>
                    </td>
                    <td className="px-4 py-3">
                      <div className="flex flex-wrap items-center gap-2"><CaseTypeBadge t={t} /><span className="font-mono text-xs text-muted">{t.code}</span>{t.isDefault && <Badge tone="teal"><Star size={12} className="mr-1" aria-hidden="true" />Default</Badge>}</div>
                      {t.description && <p className="mt-1 max-w-md text-xs text-muted">{t.description}</p>}
                    </td>
                    <td className="px-4 py-3 text-xs">
                      {t.stages.length === 0 ? <span className="text-muted">Not tracked</span> : (
                        <><span className="font-semibold text-navy">{t.stages.length} stages</span>{t.requireStage && <span className="ml-1.5 text-warning">· required before submission</span>}<p className="mt-0.5 max-w-sm truncate text-muted" title={t.stages.join(' → ')}>{t.stages.join(' → ')}</p></>
                      )}
                    </td>
                    <td className="px-4 py-3 text-right tabular"><Link to={`/cases?caseTypeId=${t.id}`} className="font-semibold text-primary hover:underline">{t.caseCount ?? 0}</Link><p className="whitespace-nowrap text-xs text-muted">{t.openCases ?? 0} open</p></td>
                    <td className="px-4 py-3">{t.isActive ? <Badge tone="green">Active</Badge> : <Badge>Inactive</Badge>}</td>
                    <td className="px-4 py-3 text-right">
                      <div className="flex justify-end gap-2">
                        <Button variant="secondary" className="min-h-8 px-3 text-xs" onClick={() => setEdit(t)}>Edit</Button>
                        {!t.isDefault && (t.caseCount ?? 0) === 0 && (
                          <button type="button" aria-label={`Delete ${t.name}`} onClick={() => confirm(`Delete case type "${t.name}"?`) && remove.mutate(t.id)} className="inline-flex h-8 w-8 items-center justify-center rounded-[8px] text-danger hover:bg-error-container"><Trash2 size={16} /></button>
                        )}
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Card>
      <p className="mt-3 text-xs text-muted">Types already used by cases cannot be deleted; deactivate them instead. Existing cases keep their type.</p>
      {edit && <CaseTypeModal type={edit === 'new' ? null : edit} onClose={() => setEdit(null)} />}
    </>
  )
}

/** Create or edit a case type, including its colour and construction stages. */
export function CaseTypeModal({ type, onClose, onSaved }: { type: CaseType | null; onClose: () => void; onSaved?: (t: CaseType) => void }) {
  const qc = useQueryClient()
  const [name, setName] = useState(type?.name ?? '')
  const [code, setCode] = useState(type?.code ?? '')
  const [description, setDescription] = useState(type?.description ?? '')
  const [color, setColor] = useState(type?.color ?? SWATCHES[0]!)
  const [stages, setStages] = useState<string[]>(type?.stages ?? [])
  const [newStage, setNewStage] = useState('')
  const [requireStage, setRequireStage] = useState(type?.requireStage ?? false)
  const [isDefault, setIsDefault] = useState(type?.isDefault ?? false)
  const [isActive, setIsActive] = useState(type?.isActive ?? true)
  const [err, setErr] = useState<string | null>(null)
  const save = useMutation({
    mutationFn: () => {
      const body = { name: name.trim(), description: description.trim() || undefined, color, stages, requireStage: stages.length ? requireStage : false, isDefault, isActive, ...(code.trim() && !type ? { code: code.trim() } : {}) }
      return type ? api.patch<CaseType>(`/case-types/${type.id}`, body) : api.post<CaseType>('/case-types', body)
    },
    onSuccess: (t) => {
      toast(type ? 'Case type updated' : 'Case type created')
      qc.invalidateQueries({ queryKey: ['case-types'] })
      qc.invalidateQueries({ queryKey: ['dashboard'] })
      onSaved?.(t)
      onClose()
    },
    onError: (e) => setErr(errorMessage(e)),
  })
  const addStage = () => {
    const v = newStage.trim()
    if (!v) return
    if (stages.some((s) => s.toLowerCase() === v.toLowerCase())) return setErr(`"${v}" is already in the list`)
    setStages([...stages, v])
    setNewStage('')
    setErr(null)
  }
  const moveStage = (i: number, d: -1 | 1) => setStages((s) => { const n = [...s]; [n[i], n[i + d]] = [n[i + d]!, n[i]!]; return n })
  const valid = name.trim().length >= 2

  return (
    <Modal open wide title={type ? `Edit ${type.name}` : 'New case type'} onClose={onClose}
      footer={<><Button variant="secondary" onClick={onClose}>Cancel</Button><Button loading={save.isPending} disabled={!valid} onClick={() => { setErr(null); save.mutate() }}>{type ? 'Save changes' : 'Create case type'}</Button></>}>
      <div className="grid gap-6 md:grid-cols-2">
        <div className="flex flex-col gap-4">
          {err && <ErrorBox error={err} />}
          <Input label="Name" required maxLength={60} placeholder="e.g. Stage Case" value={name} onChange={(e) => setName(e.target.value)} />
          <Input label="Code" maxLength={30} disabled={!!type} placeholder="Generated from the name" hint={type ? 'The code cannot be changed.' : 'Optional; letters, digits and _.'} value={code} onChange={(e) => setCode(e.target.value.toUpperCase())} />
          <Textarea label="Description (optional)" maxLength={300} value={description} onChange={(e) => setDescription(e.target.value)} />
          <fieldset>
            <legend className="mb-1.5 text-xs font-medium text-navy">Badge colour</legend>
            <div className="flex flex-wrap items-center gap-2">
              {SWATCHES.map((c) => (
                <button key={c} type="button" aria-label={`Colour ${c}`} aria-pressed={color.toLowerCase() === c.toLowerCase()} onClick={() => setColor(c)}
                  className={cx('h-8 w-8 rounded-full border-2', color.toLowerCase() === c.toLowerCase() ? 'border-navy' : 'border-white shadow-sm')} style={{ backgroundColor: c }} />
              ))}
              <input type="color" aria-label="Custom colour" value={color} onChange={(e) => setColor(e.target.value.toUpperCase())} className="h-8 w-10 cursor-pointer rounded border border-line bg-white" />
              <span className="ml-1"><CaseTypeBadge t={{ name: name.trim() || 'Preview', color }} /></span>
            </div>
          </fieldset>
          <label className="flex items-start gap-2 text-sm"><input type="checkbox" className="mt-0.5 accent-primary" checked={isDefault} disabled={type?.isDefault} onChange={(e) => setIsDefault(e.target.checked)} />
            <span>Default for new cases{type?.isDefault && <span className="block text-xs text-muted">To change the default, mark another type as default.</span>}</span></label>
          <label className="flex items-start gap-2 text-sm"><input type="checkbox" className="mt-0.5 accent-primary" checked={isActive} disabled={isDefault} onChange={(e) => setIsActive(e.target.checked)} />
            <span>Active<span className="block text-xs text-muted">Inactive types stay on existing cases but cannot be chosen for new ones.</span></span></label>
        </div>
        <div className="flex flex-col gap-3">
          <div>
            <p className="text-xs font-medium text-navy">Construction stages</p>
            <p className="text-xs text-muted">Optional. The engineer selects the stage reached during site inspection in the app.</p>
          </div>
          {stages.length === 0 ? <p className="rounded-[6px] border border-dashed border-line p-4 text-center text-sm text-muted">No stages: this type does not track construction progress.</p> : (
            <ol className="flex flex-col gap-1.5">
              {stages.map((s, i) => (
                <li key={s} className="flex items-center gap-2 rounded-[6px] border border-line bg-surface-low px-3 py-1.5 text-sm">
                  <span className="w-5 text-xs text-muted tabular">{i + 1}.</span>
                  <span className="flex-1 truncate">{s}</span>
                  <button type="button" aria-label={`Move ${s} up`} disabled={i === 0} onClick={() => moveStage(i, -1)} className="p-1 text-muted disabled:opacity-30"><ArrowUp size={14} /></button>
                  <button type="button" aria-label={`Move ${s} down`} disabled={i === stages.length - 1} onClick={() => moveStage(i, 1)} className="p-1 text-muted disabled:opacity-30"><ArrowDown size={14} /></button>
                  <button type="button" aria-label={`Remove ${s}`} onClick={() => setStages(stages.filter((_, j) => j !== i))} className="p-1 text-danger"><X size={14} /></button>
                </li>
              ))}
            </ol>
          )}
          <div className="flex gap-2">
            <input aria-label="New stage" placeholder="e.g. Roof slab" maxLength={80} value={newStage} onChange={(e) => setNewStage(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') { e.preventDefault(); addStage() } }}
              className="min-h-10 flex-1 rounded-[6px] border border-line px-3 text-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary/20" />
            <Button type="button" variant="secondary" onClick={addStage} disabled={!newStage.trim() || stages.length >= 30}>Add stage</Button>
          </div>
          <label className={cx('flex items-start gap-2 text-sm', !stages.length && 'opacity-50')}><input type="checkbox" className="mt-0.5 accent-primary" disabled={!stages.length} checked={requireStage && stages.length > 0} onChange={(e) => setRequireStage(e.target.checked)} />
            <span>Require the construction stage before the engineer can submit<span className="block text-xs text-muted">Applies only to cases of this type.</span></span></label>
          {type && type.stages.some((s) => !stages.includes(s)) && <p className="text-xs text-warning">Removed or renamed stages stay on cases where they were already recorded.</p>}
        </div>
      </div>
    </Modal>
  )
}
