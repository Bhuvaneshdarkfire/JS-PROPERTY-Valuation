import { useState, type FormEvent } from 'react'
import { Link, Navigate, useNavigate, useSearchParams } from 'react-router'
import axios from 'axios'
import { AlertCircle, ArrowRight, AlertTriangle, CheckCircle2, Eye, EyeOff, FileLock2, History, Lock, Mail, MapPinned, Shield, ShieldCheck } from 'lucide-react'
import { api, errorCode, errorMessage } from '../lib/api'
import { useAuth } from '../lib/auth'
import { PASSWORD_HINT, PASSWORD_RULE } from '../lib/format'
import { Button, ErrorBox, Input } from '../components/ui'

/** Real product facts only (no figures): what the portal does. */
const HIGHLIGHTS = [
  { icon: MapPinned, title: 'GPS-verified site photos', text: 'Field photos carry their capture time and distance from the pinned property.' },
  { icon: FileLock2, title: 'Locked report versions', text: 'Earlier PDF report versions stay unchanged for audit.' },
  { icon: History, title: 'Full audit trail', text: 'Assignments, corrections and approvals are recorded on the server.' },
]

function AuthShell({ title, subtitle, children }: { title: string; subtitle?: string; children: React.ReactNode }) {
  return (
    <main className="grid min-h-full w-full grid-cols-1 bg-canvas lg:grid-cols-12">
      <section className="blueprint-grid relative hidden flex-col justify-between bg-espresso p-10 text-on-espresso lg:col-span-5 lg:flex">
        <header className="flex items-center gap-3.5">
          <img src="/brand/mark_white.png" alt="" className="h-12 w-12 object-contain" />
          <div>
            <p className="font-display text-base font-semibold text-white">JS Property Valuation</p>
            <p className="font-mono text-xs uppercase text-ochre-container">Surveying &amp; Admin Studio</p>
          </div>
        </header>
        <div className="my-10 flex max-w-md flex-col gap-8">
          <div className="flex flex-col gap-3">
            <span className="inline-flex w-fit rounded-[4px] border border-ochre/40 bg-espresso-hover px-2.5 py-1 text-xs font-semibold uppercase tracking-wide text-ochre-container">Valuer &amp; Reviewer Portal</span>
            <img src="/brand/logo_white.png" alt="JS logo" className="h-28 w-fit object-contain" />
            <h2 className="font-display text-[28px] font-bold leading-[34px] tracking-tight text-white">Property valuation &amp; field inspection, in one place</h2>
            <p className="text-sm leading-relaxed">Assign field engineers, verify typed measurements, GPS-stamped photos and drawings, and issue approved valuation reports.</p>
          </div>
          <ul className="flex flex-col divide-y divide-primary/40 border-t border-primary/40 pt-2">
            {HIGHLIGHTS.map((h) => (
              <li key={h.title} className="flex items-start gap-3 py-3.5">
                <h.icon size={18} aria-hidden="true" className="mt-0.5 shrink-0 text-ochre-container" />
                <div><p className="text-sm font-semibold text-white">{h.title}</p><p className="text-[13px]">{h.text}</p></div>
              </li>
            ))}
          </ul>
        </div>
        <footer className="flex items-center justify-between border-t border-primary/30 pt-6 font-mono text-xs">
          <span>Portal v{__APP_VERSION__} · IST (UTC+05:30)</span>
          <span className="flex items-center gap-1.5 text-ochre-container"><ShieldCheck size={15} aria-hidden="true" />Linked to the field app</span>
        </footer>
      </section>
      <section className="flex flex-col items-center justify-center p-6 sm:p-12 lg:col-span-7">
        <div className="flex w-full max-w-md flex-col gap-6 rounded-[12px] border border-line bg-white p-8">
          <div className="flex items-center gap-3 lg:hidden">
            <img src="/brand/mark_dark.png" alt="" className="h-10 w-10 object-contain" />
            <p className="font-display text-lg font-semibold text-navy">JS Property Valuation</p>
          </div>
          <div className="flex flex-col gap-1">
            <h1 className="font-display text-[22px] font-bold leading-7 tracking-tight text-navy">{title}</h1>
            {subtitle && <p className="text-[13px] text-muted">{subtitle}</p>}
          </div>
          {children}
          <div className="flex items-center justify-between border-t border-line pt-4 text-xs text-muted">
            <span className="flex items-center gap-1.5"><Shield size={15} aria-hidden="true" />Authorized administrators only</span>
            <span className="font-mono lg:hidden">Portal v{__APP_VERSION__}</span>
          </div>
        </div>
      </section>
    </main>
  )
}

type Tone = 'error' | 'warning' | 'success'
interface Notice { tone: Tone; title: string; text: string }
const toneCls: Record<Tone, string> = {
  error: 'border-danger bg-error-container text-on-error-container',
  warning: 'border-ochre bg-ochre-container text-on-ochre-container',
  success: 'border-success bg-success-container text-on-success-container',
}
const toneIcon: Record<Tone, typeof AlertCircle> = { error: AlertCircle, warning: AlertTriangle, success: CheckCircle2 }

export function NoticeBanner({ n }: { n: Notice }) {
  const Icon = toneIcon[n.tone]
  return (
    <div role="alert" className={`flex items-start gap-2.5 rounded-[6px] border-l-4 p-3.5 ${toneCls[n.tone]}`}>
      <Icon size={20} className="mt-0.5 shrink-0" aria-hidden="true" />
      <div className="flex flex-col gap-0.5"><p className="text-sm font-semibold">{n.title}</p><p className="text-sm">{n.text}</p></div>
    </div>
  )
}

/** Turns a sign-in failure into the specific message the administrator needs. */
export function loginNotice(err: unknown): Notice {
  const msg = errorMessage(err)
  if (errorCode(err) === 'ACCOUNT_LOCKED') return { tone: 'warning', title: 'Account locked', text: msg }
  if (/disabled/i.test(msg)) return { tone: 'error', title: 'Account deactivated', text: 'This account has been deactivated. Contact another administrator.' }
  if (/administrators/i.test(msg)) return { tone: 'warning', title: 'Field engineer account', text: msg }
  if (axios.isAxiosError(err) && !err.response) return { tone: 'warning', title: 'Unable to reach server', text: msg }
  if (axios.isAxiosError(err) && err.response?.status === 401) return { tone: 'error', title: 'Invalid credentials', text: 'Email or password is incorrect. Please check and try again.' }
  return { tone: 'error', title: 'Sign-in failed', text: msg }
}

const fieldWrap = 'relative flex items-center'
const iconCls = 'pointer-events-none absolute left-3.5 text-muted'
const inputCls = 'min-h-11 w-full rounded-[6px] border border-line bg-white pl-11 pr-3.5 text-sm text-navy focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary/20'

export function LoginPage() {
  const { user, login } = useAuth()
  const nav = useNavigate()
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [show, setShow] = useState(false)
  const [errors, setErrors] = useState<{ email?: string; password?: string }>({})
  const [notice, setNotice] = useState<Notice | null>(null)
  const [busy, setBusy] = useState(false)
  if (user) return <Navigate to="/" replace />

  const submit = async (e: FormEvent) => {
    e.preventDefault()
    const errs = { email: /^\S+@\S+\.\S+$/.test(email.trim()) ? undefined : 'Enter a valid email', password: password ? undefined : 'Enter your password' }
    setErrors(errs)
    if (errs.email || errs.password) return
    setBusy(true)
    setNotice(null)
    try {
      await login(email.trim(), password)
      nav('/', { replace: true })
    } catch (err) {
      setNotice(loginNotice(err))
    } finally {
      setBusy(false)
    }
  }

  return (
    <AuthShell title="Sign in to Admin Studio" subtitle="Authorized reviewers, coordinators and administrators only.">
      {notice && <NoticeBanner n={notice} />}
      <form onSubmit={submit} noValidate className="flex flex-col gap-5">
        <div className="flex flex-col gap-1.5">
          <label htmlFor="login-email" className="text-xs font-medium text-navy">Email</label>
          <div className={fieldWrap}>
            <Mail size={20} className={iconCls} aria-hidden="true" />
            <input id="login-email" type="email" autoComplete="username" placeholder="admin@company.in" value={email} onChange={(e) => setEmail(e.target.value)} aria-invalid={!!errors.email} className={inputCls} />
          </div>
          {errors.email && <p className="text-xs text-danger">{errors.email}</p>}
        </div>
        <div className="flex flex-col gap-1.5">
          <label htmlFor="login-password" className="text-xs font-medium text-navy">Password</label>
          <div className={fieldWrap}>
            <Lock size={20} className={iconCls} aria-hidden="true" />
            <input id="login-password" type={show ? 'text' : 'password'} autoComplete="current-password" value={password} onChange={(e) => setPassword(e.target.value)} aria-invalid={!!errors.password} className={`${inputCls} pr-12`} />
            <button type="button" onClick={() => setShow((v) => !v)} aria-label={show ? 'Hide password' : 'Show password'} className="absolute right-0 inline-flex h-12 w-12 items-center justify-center text-muted hover:text-navy">
              {show ? <EyeOff size={20} /> : <Eye size={20} />}
            </button>
          </div>
          {errors.password && <p className="text-xs text-danger">{errors.password}</p>}
          <div className="flex justify-end"><Link to="/reset-password" className="py-1 text-sm font-semibold text-primary hover:text-primary-dark">Forgot password?</Link></div>
        </div>
        <Button type="submit" loading={busy} className="min-h-11 w-full">Sign in<ArrowRight size={17} aria-hidden="true" /></Button>
      </form>
    </AuthShell>
  )
}

export function ResetPasswordPage() {
  const [params] = useSearchParams()
  const [token, setToken] = useState(params.get('token') ?? '')
  const [email, setEmail] = useState('')
  const [pw, setPw] = useState('')
  const [pw2, setPw2] = useState('')
  const [msg, setMsg] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const nav = useNavigate()

  const request = async (e: FormEvent) => {
    e.preventDefault()
    setBusy(true)
    setError(null)
    try {
      await api.post('/auth/forgot-password', { email: email.trim() })
      setMsg('If an account exists for that email, a reset link has been sent. It expires in 30 minutes.')
    } catch (err) {
      setError(errorMessage(err))
    } finally {
      setBusy(false)
    }
  }

  const reset = async (e: FormEvent) => {
    e.preventDefault()
    if (!PASSWORD_RULE.test(pw)) return setError(PASSWORD_HINT)
    if (pw !== pw2) return setError('Passwords do not match')
    setBusy(true)
    setError(null)
    try {
      await api.post('/auth/reset-password', { token: token.trim(), newPassword: pw })
      nav('/login', { replace: true })
    } catch (err) {
      setError(errorMessage(err))
    } finally {
      setBusy(false)
    }
  }

  return (
    <AuthShell title="Reset password" subtitle="We will email you a secure link to set a new password.">
      {error && <ErrorBox error={error} />}
      {params.get('token') || msg ? (
        <form onSubmit={reset} className="flex flex-col gap-4">
          {msg && <NoticeBanner n={{ tone: 'success', title: 'Password reset link sent', text: msg }} />}
          {!params.get('token') && <Input label="Reset code from email" value={token} onChange={(e) => setToken(e.target.value)} required />}
          <Input label="New password" type="password" autoComplete="new-password" value={pw} onChange={(e) => setPw(e.target.value)} hint={PASSWORD_HINT} required />
          <Input label="Confirm new password" type="password" autoComplete="new-password" value={pw2} onChange={(e) => setPw2(e.target.value)} required />
          <Button type="submit" loading={busy}>Set new password</Button>
        </form>
      ) : (
        <form onSubmit={request} className="flex flex-col gap-4">
          <Input label="Email" type="email" value={email} onChange={(e) => setEmail(e.target.value)} required />
          <Button type="submit" loading={busy}>Send reset link</Button>
        </form>
      )}
      <Link to="/login" className="block text-center text-sm font-semibold text-primary hover:underline">Back to sign in</Link>
    </AuthShell>
  )
}
