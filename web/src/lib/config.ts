import { useQuery } from '@tanstack/react-query'
import { api } from './api'

export interface PhotoCategoryDef { id: string; label: string; icon: string; legacy: string; reportOrder: number; subcategories: { id: string; label: string }[] }
export interface MapsConfig { tileUrl: string | null; attribution: string; maxZoom: number; subdomains: string[]; allowEmbed: boolean; geocoderConfigured: boolean }
export interface LocationRules { accuracyBands: { maxM: number; label: string }[]; maxFixAgeSeconds: number; nearbyM: number; reviewM: number; displayDecimals: number }
export interface FormConfig {
  propertyTypes: string[]
  catalog?: { photoCategories: PhotoCategoryDef[]; unclassified: { id: string; label: string } }
  maps?: MapsConfig
  location?: LocationRules
}

/** Server-provided form definitions, photo catalogue, map provider and GPS rules. */
export function useConfig() {
  return useQuery({ queryKey: ['config'], queryFn: () => api.get<FormConfig>('/config/form-definitions'), staleTime: 10 * 60_000 })
}

export function photoCategories(cfg?: FormConfig): PhotoCategoryDef[] {
  return [...(cfg?.catalog?.photoCategories ?? [])].sort((a, b) => a.reportOrder - b.reportOrder)
}

export function photoLabel(cfg: FormConfig | undefined, cat?: string | null, sub?: string | null): string {
  const c = cfg?.catalog?.photoCategories.find((x) => x.id === cat)
  if (!c) return cfg?.catalog?.unclassified.label ?? 'Unclassified'
  const s = c.subcategories.find((x) => x.id === sub)
  return s ? `${c.label} › ${s.label}` : c.label
}
