import { useQuery } from '@tanstack/react-query'
import { api } from './api'
import type { CompanyOption } from './types'

export function useCompanyOptions() {
  return useQuery({ queryKey: ['finance-companies', 'options'], queryFn: () => api.get<CompanyOption[]>('/finance-companies/options'), staleTime: 60_000 })
}

/** Preview of the ticket format. The real number is issued atomically by the server on save. */
export function ticketPreview(prefix: string, format: string, applicant: string): string {
  // Mirrors the server's applicantSegment(): A–Z and 0–9 only, at most 20 characters.
  const name = applicant.normalize('NFKD').toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 20)
  return format === 'SEQ_ONLY' || !name ? `${prefix}-000001` : `${prefix}-${name}-000001`
}
