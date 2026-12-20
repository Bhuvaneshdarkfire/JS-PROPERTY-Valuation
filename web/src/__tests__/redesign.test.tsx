import { describe, expect, it, vi, beforeEach } from 'vitest'
import { render, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, Route, Routes } from 'react-router'
import { AxiosError, AxiosHeaders } from 'axios'
import { loginNotice } from '../pages/LoginPage'
import { ReviewQueuePage } from '../pages/ReviewQueuePage'
import { CasesPage } from '../pages/CasesPage'
import { Lifecycle } from '../pages/CaseDetailPage'

const apiMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), put: vi.fn(), patch: vi.fn(), delete: vi.fn(), blob: vi.fn(), upload: vi.fn() }))
vi.mock('../lib/api', async (orig) => ({ ...(await orig<typeof import('../lib/api')>()), api: apiMock, refreshSession: vi.fn().mockResolvedValue(null) }))

function renderAt(path: string, routePath: string, element: React.ReactNode) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(<QueryClientProvider client={qc}><MemoryRouter initialEntries={[path]}><Routes><Route path={routePath} element={element} /></Routes></MemoryRouter></QueryClientProvider>)
}
const axiosErr = (status: number, data: object) => new AxiosError('x', 'ERR', undefined, undefined, { status, data, statusText: '', headers: {}, config: { headers: new AxiosHeaders() } })
const page = <T,>(data: T[]) => ({ data, meta: { page: 1, limit: 20, total: data.length, totalPages: 1 } })
const item = { id: 'c1', referenceNo: 'BA-2026-000001', title: 'House', status: 'SUBMITTED', priority: 'NORMAL', updatedAt: '2026-12-19T04:30:00Z', createdAt: '', property: { ownerName: 'R. Kumar', city: 'Salem' }, assignedTo: { id: 'e1', fullName: 'Engineer One', email: '' } }
const detail = { ...item, version: 3, createdBy: { id: 'a', fullName: 'Admin', email: '' }, availableActions: ['start_review', 'approve', 'request_correction', 'reject'], inspection: null, valuation: null, measurements: [], drawings: [], attachments: [], report: null, reviewComments: [] }

beforeEach(() => Object.values(apiMock).forEach((m) => m.mockReset()))

describe('login messages', () => {
  it('maps API failures to specific banners', () => {
    expect(loginNotice(axiosErr(401, { message: 'Invalid email or password' })).title).toBe('Invalid credentials')
    expect(loginNotice(axiosErr(401, { message: 'Account disabled' })).title).toBe('Account deactivated')
    expect(loginNotice(axiosErr(429, { message: 'Too many failed attempts. Try again later.', code: 'ACCOUNT_LOCKED' })).title).toBe('Account locked')
    expect(loginNotice(new AxiosError('Network Error', 'ERR_NETWORK')).title).toBe('Unable to reach server')
    expect(loginNotice(new Error('This portal is for administrators. Engineers should use the mobile app.')).title).toBe('Field engineer account')
  })
})

describe('review queue', () => {
  it('lists waiting cases oldest first and records a decision with a required comment', async () => {
    apiMock.get.mockImplementation(async (url: string) => (url === '/cases' ? page([item]) : url.endsWith('/submission-check') ? { ready: true, problems: [] } : detail))
    apiMock.post.mockResolvedValue({})
    renderAt('/review', '/review', <ReviewQueuePage />)
    await userEvent.click(await screen.findByRole('button', { name: /BA-2026-000001/ }))
    expect(apiMock.get).toHaveBeenCalledWith('/cases', expect.objectContaining({ status: 'SUBMITTED,RESUBMITTED,UNDER_REVIEW', order: 'asc' }))
    const panel = await screen.findByRole('region', { name: 'Review panel' })
    await userEvent.click(await within(panel).findByRole('button', { name: 'Reject' }))
    const dialog = await screen.findByRole('dialog')
    const confirm = [...dialog.querySelectorAll('button')].find((b) => b.textContent === 'Reject')!
    expect(confirm).toBeDisabled()
    await userEvent.type(within(dialog).getByLabelText(/Comment/), 'Documents do not match the site')
    await userEvent.click(confirm)
    await waitFor(() => expect(apiMock.post).toHaveBeenCalledWith('/cases/c1/transitions', { action: 'reject', comment: 'Documents do not match the site', expectedVersion: 3 }))
  })

  it('shows an empty state instead of sample cases', async () => {
    apiMock.get.mockResolvedValue(page([]))
    renderAt('/review', '/review', <ReviewQueuePage />)
    expect(await screen.findByText('Queue is empty')).toBeInTheDocument()
  })
})

describe('cases page', () => {
  it('shows real status counts and assigns through the drawer', async () => {
    const byStatus = { NEW: 2, ASSIGNED: 1, IN_PROGRESS: 0, SUBMITTED: 0, UNDER_REVIEW: 0, CORRECTION_REQUIRED: 0, RESUBMITTED: 0, APPROVED: 4, REJECTED: 0, CANCELLED: 0 }
    apiMock.get.mockImplementation(async (url: string) => {
      if (url === '/dashboard/summary') return { byStatus, totals: { total: 7 } }
      if (url === '/engineers') return page([{ id: '11111111-1111-1111-1111-111111111111', fullName: 'Engineer Two', email: 'e2@x', isActive: true, createdAt: '', workload: { total: 3, active: 2, inReview: 1, approved: 0 } }])
      if (url === '/cases') return page([{ ...item, status: 'NEW', assignedTo: null }])
      if (url.startsWith('/config')) return { propertyTypes: [] }
      if (url === '/finance-companies/options' || url === '/case-types') return []
      return page([])
    })
    apiMock.post.mockResolvedValue({})
    renderAt('/cases', '/cases', <CasesPage />)
    const chip = await screen.findByRole('button', { name: /^Approved/ })
    await waitFor(() => expect(chip).toHaveTextContent('4'))
    await userEvent.click((await screen.findAllByRole('button', { name: 'Assign' }))[0]!)
    const drawer = await screen.findByRole('dialog', { name: 'Assign case' })
    expect(within(drawer).getByText('2 active')).toBeInTheDocument()
    await userEvent.click(within(drawer).getByRole('radio'))
    await userEvent.click(within(drawer).getByRole('button', { name: 'Assign engineer' }))
    await waitFor(() => expect(apiMock.post).toHaveBeenCalledWith('/cases/c1/assign', { engineerId: '11111111-1111-1111-1111-111111111111', comment: undefined }))
  })
})

describe('lifecycle', () => {
  it('marks the current step and closed cases', () => {
    const { rerender } = render(<Lifecycle status="UNDER_REVIEW" />)
    expect(screen.getByText('Under review').closest('li')).toHaveAttribute('aria-current', 'step')
    rerender(<Lifecycle status="CORRECTION_REQUIRED" />)
    expect(screen.getByText('Correction required')).toBeInTheDocument()
    rerender(<Lifecycle status="REJECTED" />)
    expect(screen.getByRole('status')).toHaveTextContent('rejected')
  })
})

describe('assigning finance company cases', () => {
  const eng = (id: string, fullName: string, active: number) => ({ id, fullName, email: `${id}@x`, isActive: true, createdAt: '', workload: { total: active, active, inReview: 0, approved: 0 } })
  const E1 = '11111111-1111-1111-1111-111111111111', E2 = '22222222-2222-2222-2222-222222222222'
  const fcase = { ...item, status: 'NEW', assignedTo: null, financeCompany: { id: 'f1', name: 'BAJAJ FINANCE', ticketPrefix: 'BA' } }
  const mock = (linked: object[]) => apiMock.get.mockImplementation(async (url: string) => {
    if (url === '/dashboard/summary') return { byStatus: {}, totals: { total: 1 } }
    if (url === '/engineers') return page([eng(E1, 'Anand', 2), eng(E2, 'Divya Raman', 1)])
    if (url === '/finance-companies/f1/eligible-engineers') return { engineers: linked, recommendedId: (linked[0] as { id?: string })?.id ?? null }
    if (url === '/cases') return page([fcase])
    if (url.startsWith('/config')) return { propertyTypes: [] }
    if (url === '/finance-companies/options' || url === '/case-types') return []
    return page([])
  })

  it('links an engineer to the company and assigns in one step when nobody is linked', async () => {
    mock([])
    apiMock.post.mockResolvedValue({})
    renderAt('/cases', '/cases', <CasesPage />)
    await userEvent.click((await screen.findAllByRole('button', { name: 'Assign' }))[0]!)
    const drawer = await screen.findByRole('dialog', { name: 'Assign case' })
    expect(await within(drawer).findByText(/No engineers are linked to BAJAJ FINANCE yet/)).toBeInTheDocument()
    await userEvent.click(within(drawer).getByRole('radio', { name: /Divya Raman/ }))
    expect(within(drawer).getByText(/will be linked to BAJAJ FINANCE/)).toBeInTheDocument()
    await userEvent.click(within(drawer).getByRole('button', { name: /Link & assign/ }))
    await waitFor(() => expect(apiMock.post).toHaveBeenCalledWith('/cases/c1/assign', { engineerId: E2, comment: undefined, linkEngineer: true }))
  })

  it('assigns a linked engineer without linking and marks the recommendation', async () => {
    mock([{ id: E1, activeCases: 2, activeCasesForCompany: 1, recommended: true, isActive: true }])
    apiMock.post.mockResolvedValue({})
    renderAt('/cases', '/cases', <CasesPage />)
    await userEvent.click((await screen.findAllByRole('button', { name: 'Assign' }))[0]!)
    const drawer = await screen.findByRole('dialog', { name: 'Assign case' })
    expect(await within(drawer).findByText('Recommended')).toBeInTheDocument()
    await userEvent.click(within(drawer).getByRole('radio', { name: /Anand/ }))
    await userEvent.click(within(drawer).getByRole('button', { name: 'Assign engineer' }))
    await waitFor(() => expect(apiMock.post).toHaveBeenCalledWith('/cases/c1/assign', { engineerId: E1, comment: undefined }))
  })
})

