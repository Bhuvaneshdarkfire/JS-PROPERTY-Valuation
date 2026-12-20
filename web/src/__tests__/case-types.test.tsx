import { describe, expect, it, vi, beforeEach } from 'vitest'
import { render, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, Route, Routes } from 'react-router'
import { CaseTypesPage } from '../pages/CaseTypesPage'
import { CaseFormPage } from '../pages/CaseFormPage'
import { StageTracker } from '../pages/CaseDetailPage'

const apiMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), put: vi.fn(), patch: vi.fn(), delete: vi.fn(), blob: vi.fn(), upload: vi.fn() }))
vi.mock('../lib/api', async (orig) => ({ ...(await orig<typeof import('../lib/api')>()), api: apiMock, refreshSession: vi.fn().mockResolvedValue(null) }))

function renderAt(path: string, routePath: string, element: React.ReactNode) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(<QueryClientProvider client={qc}><MemoryRouter initialEntries={[path]}><Routes><Route path={routePath} element={element} /><Route path="/cases/:id" element={<p>CASE PAGE</p>} /></Routes></MemoryRouter></QueryClientProvider>)
}
const types = [
  { id: 't1', name: 'Normal Case', code: 'NORMAL', color: '#2563EB', stages: [], requireStage: false, sortOrder: 1, isDefault: true, isActive: true, caseCount: 3, openCases: 1 },
  { id: 't2', name: 'Stage Case', code: 'STAGE', color: '#D97706', stages: ['Foundation', 'Plinth level', 'Roof slab'], requireStage: true, sortOrder: 2, isDefault: false, isActive: true, caseCount: 0, openCases: 0 },
]
beforeEach(() => Object.values(apiMock).forEach((m) => m.mockReset()))

describe('case types page', () => {
  it('lists types and creates a customised one with stages', async () => {
    apiMock.get.mockResolvedValue(types)
    apiMock.post.mockResolvedValue({ ...types[1], id: 't3', name: 'Re-valuation' })
    renderAt('/case-types', '/case-types', <CaseTypesPage />)
    expect(await screen.findByText('Normal Case')).toBeInTheDocument()
    expect(screen.getByText('Default')).toBeInTheDocument()
    expect(screen.getByText('3 stages')).toBeInTheDocument()
    // Used or default types cannot be deleted from the list.
    expect(screen.queryByRole('button', { name: 'Delete Normal Case' })).toBeNull()
    expect(screen.getByRole('button', { name: 'Delete Stage Case' })).toBeInTheDocument()

    await userEvent.click(screen.getByRole('button', { name: /New case type/ }))
    const dialog = await screen.findByRole('dialog')
    await userEvent.type(within(dialog).getByLabelText(/^Name/), 'Re-valuation')
    await userEvent.type(within(dialog).getByLabelText('New stage'), 'Visit 1{Enter}')
    await userEvent.type(within(dialog).getByLabelText('New stage'), 'Visit 2{Enter}')
    await userEvent.click(within(dialog).getByRole('button', { name: 'Colour #C98A2E' }))
    await userEvent.click(within(dialog).getByLabelText(/Require the construction stage/))
    await userEvent.click(within(dialog).getByRole('button', { name: 'Create case type' }))
    await waitFor(() => expect(apiMock.post).toHaveBeenCalledWith('/case-types', expect.objectContaining({ name: 'Re-valuation', color: '#C98A2E', stages: ['Visit 1', 'Visit 2'], requireStage: true, isDefault: false, isActive: true })))
  })
})

describe('case form', () => {
  it('pre-selects the default case type and sends the chosen one', async () => {
    apiMock.get.mockImplementation(async (url: string) => (url === '/case-types' ? types : url === '/finance-companies/options' ? [] : url.startsWith('/config') ? { propertyTypes: [] } : { data: [], meta: { page: 1, limit: 100, total: 0, totalPages: 0 } }))
    apiMock.post.mockResolvedValue({ id: 'new1' })
    renderAt('/cases/new', '/cases/new', <CaseFormPage />)
    const select = await screen.findByLabelText('Case type')
    await waitFor(() => expect(select).toHaveValue('t1'))
    await userEvent.selectOptions(select, 't2')
    expect(screen.getByText(/records the construction stage \(3 stages\); required before submission/)).toBeInTheDocument()
    await userEvent.type(screen.getByLabelText(/^Title/), 'Stage valuation of plot 12')
    for (let i = 0; i < 3; i++) await userEvent.click(screen.getByRole('button', { name: 'Next' }))
    await userEvent.click(await screen.findByRole('button', { name: 'Create case' }))
    await waitFor(() => expect(apiMock.post).toHaveBeenCalledWith('/cases', expect.objectContaining({ caseTypeId: 't2', title: 'Stage valuation of plot 12' })))
  })
})

describe('stage tracker', () => {
  it('highlights the recorded stage and the engineer estimate', () => {
    render(<StageTracker stages={['Foundation', 'Plinth level', 'Roof slab']} current="Plinth level" progress={40} required />)
    expect(screen.getByRole('list', { name: 'Construction stages' }).querySelector('[aria-current="step"]')).toHaveTextContent('Plinth level')
    expect(screen.getByRole('progressbar')).toHaveAttribute('aria-valuenow', '40')
    expect(screen.getByText(/40% complete/)).toBeInTheDocument()
  })
  it('says when no stage is recorded', () => {
    render(<StageTracker stages={['Foundation']} />)
    expect(screen.getByText(/has not recorded the construction stage/)).toBeInTheDocument()
  })
})
