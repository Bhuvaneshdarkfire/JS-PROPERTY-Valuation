import { describe, expect, it, vi, beforeEach } from 'vitest'
import { render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, Route, Routes } from 'react-router'
import { AxiosError, AxiosHeaders } from 'axios'
import { AuthProvider } from '../lib/auth'
import { LoginPage } from '../pages/LoginPage'
import { CaseDetailPage } from '../pages/CaseDetailPage'
import { validateCaseForm } from '../pages/CaseFormPage'
import { validateEngineer } from '../pages/EngineersPage'
import { errorMessage } from '../lib/api'
import { fmtNum, fmtMoney } from '../lib/format'
import { DrawingView } from '../components/DrawingView'

const apiMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), put: vi.fn(), patch: vi.fn(), delete: vi.fn(), blob: vi.fn(), upload: vi.fn() }))
vi.mock('../lib/api', async (orig) => ({ ...(await orig<typeof import('../lib/api')>()), api: apiMock, refreshSession: vi.fn().mockResolvedValue(null) }))

function renderAt(path: string, element: React.ReactNode, routePath = path) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <MemoryRouter initialEntries={[path]}>
        <AuthProvider>
          <Routes>
            <Route path={routePath} element={element} />
            <Route path="/" element={<p>HOME</p>} />
          </Routes>
        </AuthProvider>
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

beforeEach(() => Object.values(apiMock).forEach((m) => m.mockReset()))

describe('validation and formatting', () => {
  it('validates case form input like the API', () => {
    expect(validateCaseForm({ title: 'ab', referenceNo: 'bad ref!', pincode: '12', ownerPhone: 'x' } as never)).toEqual({
      title: expect.any(String), referenceNo: expect.any(String), pincode: expect.any(String), ownerPhone: expect.any(String),
    })
    expect(validateCaseForm({ title: 'Valid title', referenceNo: '', pincode: '600040', ownerPhone: '+91 98765 43210' } as never)).toEqual({})
  })

  it('validates engineer creation including password policy', () => {
    const base = { email: 'e@x.in', fullName: 'Eng', phone: '', password: 'Weakpass', employeeCode: 'ENG-9', designation: '', qualification: '', licenseNumber: '', region: '', address: '', joinedOn: '' }
    expect(validateEngineer(base, true).password).toBeDefined()
    expect(validateEngineer({ ...base, password: 'Str0ng@pass' }, true)).toEqual({})
    expect(validateEngineer({ ...base, password: '' }, false)).toEqual({}) // password not required on edit
  })

  it('never invents numbers', () => {
    expect(fmtNum(null)).toBe('—')
    expect(fmtNum('2400.000')).toBe('2,400')
    expect(fmtMoney(undefined)).toBe('—')
    expect(fmtMoney('4500000')).toBe('₹ 45,00,000.00')
  })

  it('formats API errors from the standard envelope', () => {
    const err = new AxiosError('x', '422', undefined, undefined, { status: 422, statusText: '', headers: {}, config: { headers: new AxiosHeaders() }, data: { code: 'INCOMPLETE_CASE', message: 'Case is incomplete', details: ['At least one photo is required'] } })
    expect(errorMessage(err)).toBe('Case is incomplete: At least one photo is required')
  })
})

describe('login', () => {
  it('rejects engineer accounts in the admin portal and revokes their session', async () => {
    apiMock.post.mockImplementation(async (url: string) => (url === '/auth/login' ? { accessToken: 'a', refreshToken: 'r', user: { role: 'ENGINEER' } } : undefined))
    renderAt('/login', <LoginPage />)
    await userEvent.type(await screen.findByLabelText('Email'), 'engineer1@dpb.local')
    await userEvent.type(screen.getByLabelText('Password'), 'Secret@123')
    await userEvent.click(screen.getByRole('button', { name: 'Sign in' }))
    expect(await screen.findByRole('alert')).toHaveTextContent('This portal is for administrators')
    expect(apiMock.post).toHaveBeenCalledWith('/auth/logout', { refreshToken: 'r' })
    expect(sessionStorage.getItem('dpb.rt')).toBeNull()
  })

  it('validates before calling the API', async () => {
    renderAt('/login', <LoginPage />)
    await userEvent.click(await screen.findByRole('button', { name: 'Sign in' }))
    expect(screen.getByText('Enter a valid email')).toBeInTheDocument()
    expect(apiMock.post).not.toHaveBeenCalled()
  })

  it('signs an admin in', async () => {
    apiMock.post.mockResolvedValue({ accessToken: 'a', refreshToken: 'r', user: { role: 'ADMIN' } })
    apiMock.get.mockResolvedValue({ id: 'u', fullName: 'Admin', role: 'ADMIN' })
    renderAt('/login', <LoginPage />)
    await userEvent.type(await screen.findByLabelText('Email'), 'admin@dpb.local')
    await userEvent.type(screen.getByLabelText('Password'), 'Secret@123')
    await userEvent.click(screen.getByRole('button', { name: 'Sign in' }))
    expect(await screen.findByText('HOME')).toBeInTheDocument()
  })
})

const detail = {
  id: 'c1', referenceNo: 'DPB-2026-00001', title: 'House', status: 'UNDER_REVIEW', priority: 'NORMAL', version: 4, updatedAt: '', createdAt: '',
  assignedTo: { id: 'e1', fullName: 'Engineer One', email: '' }, createdBy: { id: 'a', fullName: 'Admin', email: '' },
  availableActions: ['approve', 'request_correction', 'reject'], property: { propertyType: 'Independent House' }, inspection: null, valuation: null,
  measurements: [], drawings: [], attachments: [], report: null, reviewComments: [],
}

describe('case review', () => {
  it('requires a comment to request correction and sends expectedVersion', async () => {
    apiMock.get.mockImplementation(async (url: string) => (url.endsWith('/submission-check') ? { ready: true, problems: [] } : detail))
    apiMock.post.mockResolvedValue({})
    renderAt('/cases/c1', <CaseDetailPage />, '/cases/:id')
    await userEvent.click(await screen.findByRole('button', { name: 'Request correction' }))
    const dialog = await screen.findByRole('dialog')
    const confirmBtn = [...dialog.querySelectorAll('button')].find((b) => b.textContent === 'Request correction')!
    expect(confirmBtn).toBeDisabled()
    await userEvent.type(screen.getByLabelText(/Comment/), 'Add rear photo')
    expect(confirmBtn).toBeEnabled()
    await userEvent.click(confirmBtn)
    await waitFor(() => expect(apiMock.post).toHaveBeenCalledWith('/cases/c1/transitions', { action: 'request_correction', comment: 'Add rear photo', expectedVersion: 4 }))
  })

  it('shows valuation as empty rather than estimating it', async () => {
    apiMock.get.mockResolvedValue(detail)
    renderAt('/cases/c1?tab=valuation', <CaseDetailPage />, '/cases/:id')
    expect(await screen.findByText('No valuation details yet')).toBeInTheDocument()
  })
})

describe('drawing view', () => {
  it('labels only measured lengths', () => {
    const { container } = render(<DrawingView doc={{ unit: 'FT', points: [{ id: 'a', x: 0, y: 0 }, { id: 'b', x: 100, y: 0 }], segments: [{ id: 's', a: 'a', b: 'b', length: 40 }], shapes: [], annotations: [] }} />)
    expect(container.textContent).toContain('40 ft')
    const { container: c2 } = render(<DrawingView doc={{ unit: 'M', points: [{ id: 'a', x: 0, y: 0 }, { id: 'b', x: 100, y: 0 }], segments: [{ id: 's', a: 'a', b: 'b' }], shapes: [], annotations: [] }} />)
    expect(c2.textContent).not.toMatch(/\d+ m/)
  })
})
