import type { CaseStatus } from './types'

export const STATUS_LABEL: Record<CaseStatus, string> = {
  NEW: 'Unassigned', ASSIGNED: 'Assigned', IN_PROGRESS: 'In progress', SUBMITTED: 'Submitted', UNDER_REVIEW: 'Under review',
  CORRECTION_REQUIRED: 'Correction required', RESUBMITTED: 'Resubmitted', APPROVED: 'Approved', REJECTED: 'Rejected', CANCELLED: 'Cancelled',
}
export const STATUS_TONE: Record<CaseStatus, string> = {
  NEW: 'bg-neutral-container text-on-neutral-container', ASSIGNED: 'bg-primary-container text-on-primary-container', IN_PROGRESS: 'bg-neutral-container text-on-neutral-container',
  SUBMITTED: 'bg-ochre-container text-on-ochre-container', RESUBMITTED: 'bg-ochre-container text-on-ochre-container', UNDER_REVIEW: 'bg-ochre-container text-on-ochre-container',
  CORRECTION_REQUIRED: 'bg-error-container text-on-error-container', APPROVED: 'bg-success-container text-on-success-container', REJECTED: 'bg-error-container text-on-error-container', CANCELLED: 'bg-surface-container text-muted',
}
export const ALL_STATUSES = Object.keys(STATUS_LABEL) as CaseStatus[]

const tz = 'Asia/Kolkata'
export const fmtDate = (v?: string | null) => (v ? new Date(v).toLocaleDateString('en-IN', { day: '2-digit', month: 'short', year: 'numeric', timeZone: tz }) : '—')
export const fmtDateTime = (v?: string | null) => (v ? new Date(v).toLocaleString('en-IN', { day: '2-digit', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit', timeZone: tz }) : '—')

/** Formats decimals from the API (strings) without inventing precision; null → "—". */
export function fmtNum(v: unknown, maxDecimals = 3): string {
  if (v === null || v === undefined || v === '') return '—'
  const n = Number(v)
  return Number.isFinite(n) ? n.toLocaleString('en-IN', { maximumFractionDigits: maxDecimals }) : '—'
}
export const fmtMoney = (v: unknown) => (v === null || v === undefined || v === '' ? '—' : `₹ ${Number(v).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`)
export const unitLabel = (u?: string | null) => ({ FT: 'ft', M: 'm', SQFT: 'sq ft', SQM: 'sq m' } as Record<string, string>)[u ?? ''] ?? ''
export const humanize = (s?: string | null) => (s ?? '').toLowerCase().split('_').map((w) => w.charAt(0).toUpperCase() + w.slice(1)).join(' ')
export const fmtBytes = (n: number) => (n < 1024 ? `${n} B` : n < 1048576 ? `${(n / 1024).toFixed(0)} KB` : `${(n / 1048576).toFixed(1)} MB`)

export const PASSWORD_RULE = /^(?=.*[a-z])(?=.*[A-Z])(?=.*\d)(?=.*[^A-Za-z0-9]).{8,128}$/
export const PASSWORD_HINT = 'At least 8 characters with upper- and lower-case letters, a number and a symbol.'
