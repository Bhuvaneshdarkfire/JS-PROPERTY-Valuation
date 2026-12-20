/** Coordinates are stored at 8 decimals and displayed at 7; accuracy is shown separately. */
export const DISPLAY_DECIMALS = 7

export function fmtCoord(v: string | number | null | undefined, dp = DISPLAY_DECIMALS): string {
  if (v === null || v === undefined || v === '') return '—'
  const n = Number(v)
  return Number.isFinite(n) ? n.toFixed(dp) : '—'
}
export const fmtLatLng = (lat: unknown, lng: unknown) => (lat == null || lng == null ? '—' : `${fmtCoord(lat as number)}, ${fmtCoord(lng as number)}`)

export function haversineM(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const R = 6_371_008.8
  const rad = (d: number) => (d * Math.PI) / 180
  const a = Math.sin(rad(lat2 - lat1) / 2) ** 2 + Math.cos(rad(lat1)) * Math.cos(rad(lat2)) * Math.sin(rad(lng2 - lng1) / 2) ** 2
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(a)))
}

export const fmtDistance = (m: number | null | undefined) => (m == null ? '—' : m < 1000 ? `${m.toFixed(m < 10 ? 1 : 0)} m` : `${(m / 1000).toFixed(2)} km`)

export const VERIFICATION_LABEL: Record<string, string> = { NEARBY: 'Nearby', REVIEW: 'Review recommended', MISMATCH: 'Potential location mismatch', NO_REFERENCE: 'No assigned location' }
export const VERIFICATION_TONE: Record<string, 'green' | 'amber' | 'red' | 'slate'> = { NEARBY: 'green', REVIEW: 'amber', MISMATCH: 'red', NO_REFERENCE: 'slate' }
export const SOURCE_LABEL: Record<string, string> = { GPS: 'Device GPS', NETWORK: 'Network', FUSED: 'Device (fused)', EXIF: 'Imported EXIF', OCR: 'Read from photo text (unverified)', MAP: 'Manual map correction', ADMIN: 'Administrator' }
export const TYPE_LABEL: Record<string, string> = { ASSIGNED: 'Assigned', ENGINEER_CONFIRMED: 'Engineer confirmed', PHOTO_CAPTURE: 'Photo capture', MANUAL_CORRECTION: 'Manual correction', IMPORTED_EXIF: 'Imported (EXIF)', IMPORTED_OCR: 'Imported (OCR, unverified)' }
export const ADDRESS_STATE_LABEL: Record<string, string> = { DETECTED: 'Automatically detected', CONFIRMED: 'Engineer confirmed', CORRECTED: 'Manually corrected', PENDING: 'Pending address lookup', UNAVAILABLE: 'Address unavailable' }

export type Address = Partial<Record<'buildingName' | 'doorNumber' | 'street' | 'road' | 'locality' | 'neighbourhood' | 'village' | 'town' | 'city' | 'subdistrict' | 'district' | 'state' | 'postcode' | 'country' | 'formatted', string>>
export function addressLine(a?: Address | null): string | null {
  if (!a) return null
  if (a.formatted) return a.formatted
  const s = [a.buildingName, a.doorNumber, a.street ?? a.road, a.locality ?? a.neighbourhood, a.village ?? a.town ?? a.city, a.district, a.state, a.postcode].filter(Boolean).join(', ')
  return s || null
}

/** Web Mercator pixel position at a zoom level (256 px tiles). */
export function project(lat: number, lng: number, zoom: number) {
  const scale = 256 * 2 ** zoom
  const s = Math.sin((lat * Math.PI) / 180)
  return { x: ((lng + 180) / 360) * scale, y: (0.5 - Math.log((1 + s) / (1 - s)) / (4 * Math.PI)) * scale }
}

export interface Clusterable { id: string; lat: number; lng: number }
export interface Cluster<T extends Clusterable> { id: string; lat: number; lng: number; items: T[] }

/** Greedy screen-space clustering: points closer than `radiusPx` at this zoom are grouped. */
export function clusterPoints<T extends Clusterable>(points: T[], zoom: number, radiusPx = 40): Cluster<T>[] {
  const out: (Cluster<T> & { px: { x: number; y: number } })[] = []
  for (const p of points) {
    const px = project(p.lat, p.lng, zoom)
    const hit = out.find((c) => Math.hypot(c.px.x - px.x, c.px.y - px.y) <= radiusPx)
    if (hit) {
      hit.items.push(p)
      hit.lat = hit.items.reduce((s, i) => s + i.lat, 0) / hit.items.length
      hit.lng = hit.items.reduce((s, i) => s + i.lng, 0) / hit.items.length
    } else out.push({ id: p.id, lat: p.lat, lng: p.lng, items: [p], px })
  }
  return out.map(({ px: _px, ...c }) => c)
}
