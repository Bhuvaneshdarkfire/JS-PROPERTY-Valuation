import { useQuery } from '@tanstack/react-query'
import { Bell, ChevronsLeft, ChevronsRight, Tags, ClipboardCheck, FolderOpen, History, Landmark, LayoutDashboard, LogOut, Menu, Plus, Search, Settings, UserCog, Users, X, type LucideIcon } from 'lucide-react'
import { useState, type FormEvent } from 'react'
import { Link, NavLink, Outlet, useLocation, useNavigate } from 'react-router'
import { api } from '../lib/api'
import { useAuth } from '../lib/auth'
import type { Paginated } from '../lib/types'
import { cx } from './ui'

interface NavItem { to: string; label: string; icon: LucideIcon; end?: boolean; badge?: 'review' | 'unread' }
const MAIN: NavItem[] = [
  { to: '/', label: 'Dashboard', icon: LayoutDashboard, end: true },
  { to: '/cases', label: 'Cases', icon: FolderOpen },
  { to: '/review', label: 'Review Queue', icon: ClipboardCheck, badge: 'review' },
]
const DIRECTORY: NavItem[] = [
  { to: '/engineers', label: 'Engineers', icon: Users },
  { to: '/finance-companies', label: 'Finance Companies', icon: Landmark },
  { to: '/case-types', label: 'Case Types', icon: Tags },
]
const ADMIN: NavItem[] = [
  { to: '/admins', label: 'Users & Admins', icon: UserCog },
  { to: '/notifications', label: 'Notifications', icon: Bell, badge: 'unread' },
  { to: '/audit', label: 'Audit Logs', icon: History },
  { to: '/settings', label: 'Settings', icon: Settings },
]
const SECTION: Record<string, string> = {
  '': 'Dashboard', cases: 'Cases', review: 'Review Queue', engineers: 'Engineers', 'finance-companies': 'Finance Companies', 'case-types': 'Case Types',
  admins: 'Users & Admins', notifications: 'Notifications', audit: 'Audit Logs', settings: 'Settings',
}

/** Setup & governance pages share one sub-navigation. */
const SETUP = [...DIRECTORY, ...ADMIN]
function SetupTabs() {
  return (
    <nav aria-label="Setup & governance" className="mb-6 flex gap-6 overflow-x-auto border-b border-line">
      {SETUP.map((n) => (
        <NavLink key={n.to} to={n.to} className={({ isActive }) => cx('-mb-px whitespace-nowrap border-b-2 py-3 text-[13px] transition-colors duration-150', isActive ? 'border-primary font-semibold text-primary' : 'border-transparent font-medium text-muted hover:text-navy')}>{n.label}</NavLink>
      ))}
    </nav>
  )
}

export const REVIEW_STATUSES = 'SUBMITTED,RESUBMITTED,UNDER_REVIEW'

/** Number of cases waiting for an administrator (shown on the Review Queue menu item). */
export function useReviewCount() {
  return useQuery({
    queryKey: ['cases', 'review-count'],
    queryFn: () => api.get<Paginated<unknown>>('/cases', { status: REVIEW_STATUSES, limit: 1 }),
    select: (r) => r.meta.total,
    refetchInterval: 60_000,
  })
}

const initials = (name?: string) => (name ?? '?').split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]!.toUpperCase()).join('')

export function Layout() {
  const { user, logout } = useAuth()
  const [open, setOpen] = useState(false)
  const [slim, setSlim] = useState(() => typeof localStorage !== 'undefined' && localStorage.getItem('js.sidebar') === 'slim')
  const toggleSlim = () => setSlim((v) => { localStorage.setItem('js.sidebar', v ? 'full' : 'slim'); return !v })
  const [q, setQ] = useState('')
  const nav = useNavigate()
  const loc = useLocation()
  const unread = useQuery({
    queryKey: ['notifications', 'unread'],
    queryFn: () => api.get<{ data: unknown[]; meta: { total: number } }>('/notifications', { unreadOnly: true, limit: 1 }),
    refetchInterval: 60_000,
  })
  const review = useReviewCount()
  const counts = { unread: unread.data?.meta.total ?? 0, review: review.data ?? 0 }
  const seg = loc.pathname.split('/')[1] ?? ''
  const crumbs = ['Portal', SECTION[seg] ?? seg, ...(seg === 'cases' && loc.pathname.split('/')[2] ? [loc.pathname.split('/')[2] === 'new' ? 'New case' : 'Case workspace'] : [])]

  const search = (e: FormEvent) => {
    e.preventDefault()
    if (q.trim()) nav(`/cases?search=${encodeURIComponent(q.trim())}`)
  }

  const item = (n: NavItem) => (
    <NavLink key={n.to} to={n.to} end={n.end} onClick={() => setOpen(false)} title={slim ? n.label : undefined}
      className={({ isActive }) => cx('relative flex min-h-10 items-center justify-between gap-3 rounded-[6px] px-3 py-2 text-[13px] font-semibold transition-colors duration-150', isActive ? 'bg-espresso-hover text-white' : 'text-on-espresso/85 hover:bg-espresso-hover hover:text-white')}>
      {({ isActive }) => (
        <>
          {isActive && <span aria-hidden="true" className="absolute bottom-1.5 left-0 top-1.5 w-1 rounded-r-[4px] bg-primary" />}
          <span className="flex items-center gap-3"><n.icon size={19} aria-hidden="true" className={isActive ? 'text-ochre-container' : undefined} /><span className={cx(slim && 'lg:sr-only')}>{n.label}</span></span>
          {n.badge && counts[n.badge] > 0 && (
            <span className={cx('rounded-full px-2 py-0.5 font-mono text-xs', slim && 'lg:absolute lg:right-0.5 lg:top-0.5 lg:px-1.5 lg:text-[10px]', n.badge === 'review' ? 'bg-primary text-white' : 'bg-ochre text-espresso')}>{counts[n.badge]}</span>
          )}
        </>
      )}
    </NavLink>
  )
  const group = (label: string, items: NavItem[]) => (
    <nav aria-label={label} className="flex flex-col gap-1">
      <p className={cx('px-3 pb-1 text-xs font-semibold uppercase tracking-wide text-ochre-container', slim && 'lg:sr-only')}>{label}</p>
      {items.map(item)}
    </nav>
  )

  return (
    <div className="flex min-h-full">
      <a href="#main" className="sr-only focus:not-sr-only focus:absolute focus:left-2 focus:top-2 focus:z-50 focus:bg-white focus:p-2">Skip to content</a>
      <aside className={cx('fixed inset-y-0 left-0 z-40 flex w-60 shrink-0 flex-col justify-between bg-espresso text-on-espresso transition-[transform,width] duration-150 lg:sticky lg:top-0 lg:h-screen lg:translate-x-0', slim && 'lg:w-[72px]', open ? 'translate-x-0' : '-translate-x-full')}>
        <div className="flex flex-col overflow-y-auto">
          <div className="flex h-16 items-center gap-3 border-b border-white/10 px-4">
            <img src="/brand/mark_white.png" alt="" className="h-9 w-9 shrink-0 object-contain" />
            <div className={cx('min-w-0', slim && 'lg:hidden')}>
              <p className="truncate font-display text-sm font-semibold leading-tight text-white">JS Valuation</p>
              <p className="truncate font-mono text-[11px] uppercase text-ochre-container">{user?.organization?.name ?? 'Admin Studio'}</p>
            </div>
            <button className="ml-auto rounded p-1 text-on-espresso lg:hidden" aria-label="Close menu" onClick={() => setOpen(false)}><X size={20} /></button>
          </div>
          <div className="flex flex-col gap-5 px-3 py-4">
            {group('Operations', MAIN)}
            {group('Directory & Rules', DIRECTORY)}
            {group('Governance', ADMIN)}
          </div>
        </div>
        <div className="flex flex-col gap-2 border-t border-white/10 p-3">
          <div className={cx('flex items-center gap-3 px-1', slim && 'lg:justify-center')}>
            <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full border border-primary bg-espresso-hover text-sm font-semibold text-white">{initials(user?.fullName)}</span>
            <div className={cx('min-w-0', slim && 'lg:hidden')}>
              <p className="truncate text-sm font-semibold text-white">{user?.fullName}</p>
              <p className="truncate text-xs text-on-espresso/70">Administrator</p>
            </div>
          </div>
          <div className={cx('flex items-center justify-between px-1 pt-1 text-xs', slim && 'lg:flex-col lg:gap-2')}>
            <Link to="/settings" className={cx('font-medium text-on-espresso/80 hover:text-white', slim && 'lg:hidden')}>Account</Link>
            <button onClick={logout} aria-label="Logout" className="inline-flex items-center gap-1 font-medium text-on-espresso/80 hover:text-white"><LogOut size={15} aria-hidden="true" /><span className={cx(slim && 'lg:sr-only')}>Logout</span></button>
            <button onClick={toggleSlim} aria-label={slim ? 'Expand sidebar' : 'Collapse sidebar'} className="hidden rounded p-1 text-on-espresso/80 hover:bg-espresso-hover hover:text-white lg:inline-flex">{slim ? <ChevronsRight size={16} /> : <ChevronsLeft size={16} />}</button>
          </div>
          <p className={cx('px-1 font-mono text-[11px] text-on-espresso/60', slim && 'lg:hidden')}>IST · Portal v{__APP_VERSION__}</p>
        </div>
      </aside>
      {open && <div className="fixed inset-0 z-30 bg-espresso/50 lg:hidden" onClick={() => setOpen(false)} />}
      <div className="flex min-w-0 flex-1 flex-col">
        <header className="sticky top-0 z-20 flex h-16 items-center justify-between gap-4 border-b border-line bg-white px-4 lg:px-6">
          <div className="flex min-w-0 items-center gap-3">
            <button className="inline-flex h-10 w-10 items-center justify-center rounded-[6px] text-navy hover:bg-surface-low lg:hidden" aria-label="Open menu" onClick={() => setOpen(true)}><Menu size={22} /></button>
            <div className="min-w-0">
              <nav aria-label="Breadcrumb" className="truncate text-xs text-muted">{crumbs.join(' / ')}</nav>
              <p className="truncate font-display text-lg font-semibold text-navy">{SECTION[seg] ?? 'Portal'}</p>
            </div>
          </div>
          <div className="flex items-center gap-3">
            <form onSubmit={search} role="search" className="relative hidden items-center md:flex">
              <Search size={18} className="pointer-events-none absolute left-3 text-muted" aria-hidden="true" />
              <input type="search" aria-label="Search cases" value={q} onChange={(e) => setQ(e.target.value)} placeholder="Search case ID or owner…"
                className="min-h-10 w-72 rounded-[6px] border border-line bg-surface-low pl-9 pr-3 text-sm placeholder:text-muted focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary/20" />
            </form>
            <Link to="/notifications" aria-label={`Notifications, ${counts.unread} unread`} className="relative inline-flex h-9 w-9 items-center justify-center rounded-[6px] border border-line text-navy hover:bg-surface-low">
              <Bell size={20} aria-hidden="true" />
              {counts.unread > 0 && <span aria-hidden="true" className="absolute right-1.5 top-1.5 flex h-4 min-w-4 items-center justify-center rounded-full bg-primary px-1 font-mono text-[10px] font-semibold text-white">{counts.unread}</span>}
            </Link>
            <Link to="/cases/new" className="inline-flex min-h-9 items-center gap-1.5 rounded-[6px] bg-primary px-3.5 text-sm font-semibold text-white hover:bg-primary-dark">
              <Plus size={18} aria-hidden="true" /><span className="hidden sm:inline">Create Case</span>
            </Link>
          </div>
        </header>
        <main id="main" className="mx-auto w-full max-w-7xl flex-1 p-4 lg:p-6">
          {SETUP.some((n) => n.to === `/${seg}`) && <SetupTabs />}
          <Outlet />
        </main>
      </div>
    </div>
  )
}

export function PageHeader({ title, subtitle, actions }: { title: React.ReactNode; subtitle?: React.ReactNode; actions?: React.ReactNode }) {
  return (
    <div className="mb-6 flex flex-wrap items-start justify-between gap-4">
      <div>
        <h1 className="font-display text-[22px] font-bold leading-7 tracking-tight text-navy">{title}</h1>
        {subtitle && <div className="mt-1 text-sm text-muted">{subtitle}</div>}
      </div>
      {actions && <div className="flex flex-wrap gap-2">{actions}</div>}
    </div>
  )
}
