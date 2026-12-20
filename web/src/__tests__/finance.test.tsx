import { describe, expect, it, vi, beforeEach } from 'vitest'
import { render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, Route, Routes } from 'react-router'
import { CaseFormPage } from '../pages/CaseFormPage'

const apiMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), put: vi.fn(), patch: vi.fn(), delete: vi.fn(), blob: vi.fn(), upload: vi.fn() }))
vi.mock('../lib/api', async (orig) => ({ ...(await orig<typeof import('../lib/api')>()), api: apiMock }))

const COMPANY = '11111111-1111-4111-8111-111111111111'
beforeEach(() => {
  Object.values(apiMock).forEach((m) => m.mockReset())
  apiMock.get.mockImplementation(async (url: string) => {
    if (url === '/finance-companies/options') return [{ id: COMPANY, name: 'Bajaj Finance', ticketPrefix: 'BA', ticketFormat: 'NAME_SEQ', isActive: true }]
    if (url === '/engineers') return { data: [], meta: { page: 1, limit: 100, total: 0, totalPages: 1 } }
    if (url === `/finance-companies/${COMPANY}/eligible-engineers`)
      return { recommendedId: 'e2', engineers: [
        { id: 'e2', fullName: 'Priya', email: 'p@x', isActive: true, activeCases: 1, activeCasesForCompany: 0, recommended: true },
        { id: 'e1', fullName: 'Arun', email: 'a@x', isActive: true, activeCases: 4, activeCasesForCompany: 2, recommended: false },
      ] }
    throw new Error(url)
  })
})

describe('create case wizard', () => {
  it('requires the applicant, shows eligible engineers with workload and posts without a client-side ticket', async () => {
    apiMock.post.mockResolvedValue({ id: 'c9', referenceNo: 'BA-RAMESH-000001' })
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    render(<QueryClientProvider client={qc}><MemoryRouter initialEntries={['/cases/new']}><Routes><Route path="/cases/new" element={<CaseFormPage />} /><Route path="/cases/:id" element={<p>DETAIL</p>} /></Routes></MemoryRouter></QueryClientProvider>)
    const u = userEvent.setup()
    await waitFor(() => expect(screen.getByRole('option', { name: 'Bajaj Finance (BA)' })).toBeInTheDocument())
    await u.selectOptions(screen.getByLabelText('Finance company'), COMPANY)
    expect(screen.queryByLabelText('Reference no.')).toBeNull() // the server issues the ticket
    await u.type(screen.getByLabelText(/^Title/), 'Plot valuation')
    await u.click(screen.getByRole('button', { name: 'Next' }))
    expect(screen.getByText('Applicant name is required for finance company cases')).toBeInTheDocument()
    await u.type(screen.getByLabelText(/^Applicant name/), 'Ramesh')
    expect(screen.getByText('BA-RAMESH-000001')).toBeInTheDocument()
    await u.click(screen.getByRole('button', { name: 'Next' }))
    await u.type(screen.getByLabelText('City'), 'Chennai')
    await u.click(screen.getByRole('button', { name: 'Next' }))
    expect(await screen.findByText('Recommended')).toBeInTheDocument()
    expect(screen.getByText('4 active · 2 for this company')).toBeInTheDocument()
    await u.click(screen.getByLabelText(/Arun/))
    await u.click(screen.getByRole('button', { name: 'Next' }))
    expect(screen.getByText('Arun')).toBeInTheDocument()
    await u.click(screen.getByRole('button', { name: 'Create case' }))
    await waitFor(() => expect(apiMock.post).toHaveBeenCalledWith('/cases', { financeCompanyId: COMPANY, applicantName: 'Ramesh', title: 'Plot valuation', priority: 'NORMAL', city: 'Chennai', assignedToId: 'e1' }))
    expect(await screen.findByText('DETAIL')).toBeInTheDocument()
  })
})
