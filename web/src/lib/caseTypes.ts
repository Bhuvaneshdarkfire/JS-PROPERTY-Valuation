import { useQuery } from '@tanstack/react-query'
import { api } from './api'
import type { CaseType } from './types'

/** All case types in display order (admin). */
export function useCaseTypes() {
  return useQuery({ queryKey: ['case-types'], queryFn: () => api.get<CaseType[]>('/case-types'), staleTime: 60_000 })
}

/** Readable text colour (navy or white) for a #RRGGBB badge background. */
export function onColor(hex: string) {
  const n = parseInt(hex.slice(1), 16)
  const [r, g, b] = [(n >> 16) & 255, (n >> 8) & 255, n & 255]
  return 0.299 * r + 0.587 * g + 0.114 * b > 160 ? '#0F172A' : '#FFFFFF'
}
