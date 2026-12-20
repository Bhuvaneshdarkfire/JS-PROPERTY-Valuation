import { useEffect, useId, useRef, useState, type ButtonHTMLAttributes, type InputHTMLAttributes, type ReactNode, type SelectHTMLAttributes, type TextareaHTMLAttributes } from 'react'
import { STATUS_LABEL, STATUS_TONE } from '../lib/format'
import type { CaseStatus } from '../lib/types'

const cx = (...c: (string | false | null | undefined)[]) => c.filter(Boolean).join(' ')

type Variant = 'primary' | 'secondary' | 'danger' | 'ghost' | 'success' | 'dark' | 'ochre'
const variants: Record<Variant, string> = {
  primary: 'bg-primary text-white hover:bg-primary-dark disabled:bg-slate-300',
  secondary: 'bg-white text-navy border border-line hover:bg-surface-low disabled:text-slate-400',
  danger: 'bg-danger text-white hover:brightness-90 disabled:opacity-40',
  success: 'bg-success text-white hover:brightness-90 disabled:opacity-40',
  ghost: 'text-primary hover:bg-primary-container/60 disabled:text-slate-400',
  dark: 'bg-espresso text-white hover:bg-espresso-hover disabled:bg-slate-300',
  ochre: 'bg-ochre text-espresso hover:brightness-95 disabled:bg-slate-300',
}

export function Button({ variant = 'primary', loading, className, children, disabled, ...p }: ButtonHTMLAttributes<HTMLButtonElement> & { variant?: Variant; loading?: boolean }) {
  return (
    <button {...p} disabled={disabled || loading} className={cx('inline-flex items-center justify-center gap-2 rounded-[6px] px-4 min-h-10 text-[13px] font-semibold transition-colors duration-150 disabled:cursor-not-allowed', variants[variant], className)}>
      {loading && <Spinner small />}
      {children}
    </button>
  )
}

export function Spinner({ small }: { small?: boolean }) {
  return <span role="status" aria-label="Loading" className={cx('inline-block animate-spin rounded-full border-2 border-current border-t-transparent', small ? 'h-4 w-4' : 'h-6 w-6 text-teal')} />
}

export function Field({ label, error, hint, required, children, id }: { label: string; error?: string | null; hint?: string; required?: boolean; children: ReactNode; id?: string }) {
  return (
    <div className="flex flex-col gap-1">
      <label htmlFor={id} className="text-xs font-medium tracking-wide text-navy">
        {label}
        {required && <span className="text-danger"> *</span>}
      </label>
      {children}
      {error ? <p className="text-xs text-danger" role="alert">{error}</p> : hint ? <p className="text-xs text-muted">{hint}</p> : null}
    </div>
  )
}

const inputCls = 'min-h-10 rounded-[6px] border border-line bg-white px-3.5 text-sm text-navy placeholder:text-slate-400 focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary/20 disabled:bg-surface-low'

export function Input({ label, error, hint, className, ...p }: InputHTMLAttributes<HTMLInputElement> & { label: string; error?: string | null; hint?: string }) {
  const id = useId()
  return (
    <Field label={label} error={error} hint={hint} required={p.required} id={id}>
      <input id={id} {...p} aria-invalid={!!error} className={cx(inputCls, error && 'border-danger', className)} />
    </Field>
  )
}

export function Select({ label, error, options, placeholder, ...p }: SelectHTMLAttributes<HTMLSelectElement> & { label: string; error?: string | null; options: { value: string; label: string }[]; placeholder?: string }) {
  const id = useId()
  return (
    <Field label={label} error={error} required={p.required} id={id}>
      <select id={id} {...p} className={cx(inputCls, error && 'border-danger')}>
        {placeholder !== undefined && <option value="">{placeholder}</option>}
        {options.map((o) => (
          <option key={o.value} value={o.value}>{o.label}</option>
        ))}
      </select>
    </Field>
  )
}

export function Textarea({ label, error, hint, ...p }: TextareaHTMLAttributes<HTMLTextAreaElement> & { label: string; error?: string | null; hint?: string }) {
  const id = useId()
  return (
    <Field label={label} error={error} hint={hint} required={p.required} id={id}>
      <textarea id={id} {...p} className={cx('min-h-24 rounded-[6px] border border-line bg-white p-3 text-sm focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary/20', error && 'border-danger')} />
    </Field>
  )
}

export function Card({ title, actions, children, className, padded = true }: { title?: ReactNode; actions?: ReactNode; children: ReactNode; className?: string; padded?: boolean }) {
  return (
    <section className={cx('rounded-[8px] border border-line bg-white', className)}>
      {(title || actions) && (
        <header className="flex flex-wrap items-center justify-between gap-3 border-b border-line px-5 py-3.5">
          <h2 className="font-display text-base font-semibold text-navy">{title}</h2>
          <div className="flex items-center gap-2">{actions}</div>
        </header>
      )}
      <div className={padded ? 'p-5' : ''}>{children}</div>
    </section>
  )
}

export function StatusBadge({ status }: { status: CaseStatus }) {
  return <span className={cx('inline-flex items-center rounded-[4px] px-2 py-0.5 text-xs font-semibold whitespace-nowrap', STATUS_TONE[status])}>{STATUS_LABEL[status]}</span>
}

export function Badge({ children, tone = 'slate' }: { children: ReactNode; tone?: 'slate' | 'red' | 'green' | 'amber' | 'teal' }) {
  const t = { slate: 'bg-surface-container text-slate-700', red: 'bg-error-container text-on-error-container', green: 'bg-success-container text-on-success-container', amber: 'bg-warning-container text-on-warning-container', teal: 'bg-primary-container text-on-primary-container' }[tone]
  return <span className={cx('inline-flex items-center rounded-[4px] px-2 py-0.5 text-xs font-semibold', t)}>{children}</span>
}

export function InfoGrid({ rows }: { rows: [string, ReactNode][] }) {
  return (
    <dl className="grid grid-cols-1 gap-x-6 gap-y-3 sm:grid-cols-2">
      {rows.map(([k, v]) => (
        <div key={k} className="flex flex-col">
          <dt className="text-xs text-muted">{k}</dt>
          <dd className="text-sm text-slate-900 break-words">{v === null || v === undefined || v === '' ? '—' : v}</dd>
        </div>
      ))}
    </dl>
  )
}

export function EmptyState({ title, message, action }: { title: string; message?: string; action?: ReactNode }) {
  return (
    <div className="flex flex-col items-center gap-2 px-6 py-12 text-center">
      <p className="font-semibold text-slate-700">{title}</p>
      {message && <p className="max-w-md text-sm text-muted">{message}</p>}
      {action}
    </div>
  )
}

export function ErrorBox({ error, onRetry }: { error: string; onRetry?: () => void }) {
  return (
    <div role="alert" className="flex items-center justify-between gap-3 rounded-[6px] border-l-4 border-danger bg-error-container px-4 py-3 text-sm text-on-error-container">
      <span>{error}</span>
      {onRetry && <Button variant="secondary" onClick={onRetry}>Retry</Button>}
    </div>
  )
}

export function Loading({ label = 'Loading…' }: { label?: string }) {
  return (
    <div className="flex items-center justify-center gap-3 py-16 text-sm text-muted">
      <Spinner /> {label}
    </div>
  )
}

export function Modal({ open, title, onClose, children, footer, wide }: { open: boolean; title: string; onClose: () => void; children: ReactNode; footer?: ReactNode; wide?: boolean }) {
  const ref = useRef<HTMLDialogElement>(null)
  useEffect(() => {
    const d = ref.current
    if (!d) return
    if (open && !d.open) d.showModal?.()
    if (!open && d.open) d.close?.()
  }, [open])
  if (!open) return null
  return (
    <dialog ref={ref} onCancel={(e) => { e.preventDefault(); onClose() }} aria-label={title} open={typeof HTMLDialogElement === 'undefined' || !HTMLDialogElement.prototype.showModal ? true : undefined}
      className={cx('m-auto w-[calc(100%-2rem)] rounded-[12px] border border-line p-0 shadow-xl backdrop:bg-navy/40', wide ? 'max-w-4xl' : 'max-w-lg')}>
      <div className="flex items-center justify-between border-b border-line px-5 py-3">
        <h2 className="font-display text-lg font-semibold text-navy">{title}</h2>
        <button aria-label="Close" onClick={onClose} className="inline-flex h-9 w-9 items-center justify-center rounded-[6px] text-muted hover:bg-surface-low">✕</button>
      </div>
      <div className="max-h-[70vh] overflow-y-auto p-5">{children}</div>
      {footer && <div className="flex justify-end gap-2 border-t border-line px-5 py-3">{footer}</div>}
    </dialog>
  )
}

/** Right-hand side panel (assignment, quick details). Closes on Escape or backdrop click. */
export function Drawer({ open, title, subtitle, onClose, children, footer }: { open: boolean; title: string; subtitle?: ReactNode; onClose: () => void; children: ReactNode; footer?: ReactNode }) {
  useEffect(() => {
    if (!open) return
    const k = (e: KeyboardEvent) => e.key === 'Escape' && onClose()
    window.addEventListener('keydown', k)
    return () => window.removeEventListener('keydown', k)
  }, [open, onClose])
  if (!open) return null
  return (
    <div className="fixed inset-0 z-50 flex justify-end">
      <div className="absolute inset-0 bg-navy/40" onClick={onClose} aria-hidden="true" />
      <aside role="dialog" aria-modal="true" aria-label={title} className="relative flex h-full w-full max-w-md flex-col border-l border-line bg-white shadow-2xl">
        <header className="flex items-start justify-between gap-3 bg-espresso px-5 py-4 text-white">
          <div className="min-w-0"><h2 className="font-display text-lg font-semibold text-white">{title}</h2>{subtitle && <div className="mt-1 text-sm text-on-espresso/80">{subtitle}</div>}</div>
          <button aria-label="Close" onClick={onClose} className="inline-flex h-9 w-9 shrink-0 items-center justify-center rounded-[6px] text-on-espresso hover:bg-espresso-hover">✕</button>
        </header>
        <div className="flex-1 overflow-y-auto p-5">{children}</div>
        {footer && <footer className="flex justify-end gap-2 border-t border-line bg-surface-low px-5 py-3">{footer}</footer>}
      </aside>
    </div>
  )
}

export function Pagination({ page, totalPages, total, onPage }: { page: number; totalPages: number; total: number; onPage: (p: number) => void }) {
  if (total === 0) return null
  return (
    <div className="flex items-center justify-between border-t border-line px-5 py-3 text-sm text-muted">
      <span>{total} result{total === 1 ? '' : 's'}</span>
      <div className="flex items-center gap-2">
        <Button variant="secondary" disabled={page <= 1} onClick={() => onPage(page - 1)}>Previous</Button>
        <span>Page {page} of {Math.max(totalPages, 1)}</span>
        <Button variant="secondary" disabled={page >= totalPages} onClick={() => onPage(page + 1)}>Next</Button>
      </div>
    </div>
  )
}

/** Minimal toast system (no dependency). */
type Toast = { id: number; text: string; error?: boolean }
let push: ((t: Omit<Toast, 'id'>) => void) | null = null
// eslint-disable-next-line react-refresh/only-export-components
export const toast = (text: string, error = false) => push?.({ text, error })

export function Toaster() {
  const [items, setItems] = useState<Toast[]>([])
  useEffect(() => {
    let n = 0
    push = (t) => {
      const id = ++n
      setItems((xs) => [...xs, { ...t, id }])
      setTimeout(() => setItems((xs) => xs.filter((x) => x.id !== id)), t.error ? 7000 : 4000)
    }
    return () => { push = null }
  }, [])
  return (
    <div aria-live="polite" className="fixed bottom-4 right-4 z-50 flex flex-col gap-2">
      {items.map((t) => (
        <div key={t.id} className={cx('max-w-sm rounded-[6px] px-4 py-3 text-sm text-white shadow-lg', t.error ? 'bg-danger' : 'bg-espresso')}>{t.text}</div>
      ))}
    </div>
  )
}

/** KPI tile: label, big mono number, optional icon and note. Values always come from the API. */
export function KpiCard({ label, value, icon, note, tone = 'ink', to, onClick }: { label: string; value: ReactNode; icon?: ReactNode; note?: ReactNode; tone?: 'ink' | 'primary' | 'ochre' | 'success' | 'danger'; to?: string; onClick?: () => void }) {
  const color = { ink: 'text-navy', primary: 'text-primary', ochre: 'text-ochre-dark', success: 'text-success', danger: 'text-danger' }[tone]
  const body = (
    <>
      <div className="flex items-center justify-between gap-2">
        <span className="text-xs font-medium text-muted">{label}</span>
        {icon && <span className={cx('flex h-7 w-7 items-center justify-center rounded-[4px] bg-surface-low', color)}>{icon}</span>}
      </div>
      <span className={cx('font-mono text-2xl font-semibold tracking-tight', color)}>{value}</span>
      {note && <span className="text-xs font-semibold text-muted">{note}</span>}
    </>
  )
  const cls = 'flex flex-col justify-between gap-2 rounded-[8px] border border-line bg-white p-4 text-left'
  if (to) return <a href={to} onClick={(e) => { if (onClick) { e.preventDefault(); onClick() } }} className={cx(cls, 'hover:border-primary/50')}>{body}</a>
  if (onClick) return <button type="button" onClick={onClick} className={cx(cls, 'hover:border-primary/50')}>{body}</button>
  return <div className={cls}>{body}</div>
}

/** Tinted strip with a coloured left edge (alerts, notes, previews). */
export function AlertStrip({ tone = 'error', title, children, icon }: { tone?: 'error' | 'ochre' | 'success' | 'primary'; title?: ReactNode; children?: ReactNode; icon?: ReactNode }) {
  const t = { error: 'bg-error-container border-danger text-on-error-container', ochre: 'bg-ochre-container border-ochre text-on-ochre-container', success: 'bg-success-container border-success text-on-success-container', primary: 'bg-primary-container border-primary text-on-primary-container' }[tone]
  return (
    <div role={tone === 'error' ? 'alert' : undefined} className={cx('flex items-start gap-2.5 rounded-[6px] border-l-4 p-3.5 text-sm', t)}>
      {icon && <span className="mt-0.5 shrink-0">{icon}</span>}
      <div className="min-w-0 flex-1">{title && <p className="font-semibold">{title}</p>}{children}</div>
    </div>
  )
}

export { cx }
