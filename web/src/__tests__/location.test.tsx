import { describe, expect, it, vi, beforeEach } from 'vitest'
import { render, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { buildMarkers, LocationTab, type CaseLocations } from '../pages/LocationTab'
import { clusterPoints, fmtCoord, haversineM } from '../lib/geo'
import type { Attachment, CaseDetail } from '../lib/types'

const apiMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), put: vi.fn(), patch: vi.fn(), delete: vi.fn(), blob: vi.fn(), upload: vi.fn() }))
vi.mock('../lib/api', async (orig) => ({ ...(await orig<typeof import('../lib/api')>()), api: apiMock }))

// Leaflet is replaced by a probe that records exactly what react-leaflet receives.
const drawn = vi.hoisted(() => ({ markers: [] as { lat: number; lng: number; html: string }[], circles: [] as { lat: number; lng: number; r: number }[] }))
vi.mock('react-leaflet', () => ({
  MapContainer: ({ children }: { children: React.ReactNode }) => <div data-testid="map">{children}</div>,
  TileLayer: ({ attribution }: { attribution: string }) => <span data-testid="tiles">{attribution}</span>,
  Marker: ({ position, icon, eventHandlers, children }: { position: [number, number]; icon: { options: { html: string } }; eventHandlers?: { click?: () => void }; children?: React.ReactNode }) => {
    drawn.markers.push({ lat: position[0], lng: position[1], html: icon.options.html })
    return <button data-testid="marker" data-lat={position[0]} data-lng={position[1]} onClick={eventHandlers?.click} dangerouslySetInnerHTML={{ __html: icon.options.html }} aria-label={String(children ? 'marker' : '')} />
  },
  Circle: ({ center, radius }: { center: [number, number]; radius: number }) => {
    drawn.circles.push({ lat: center[0], lng: center[1], r: radius })
    return null
  },
  Tooltip: () => null,
  useMap: () => ({ getZoom: () => 18, setView: vi.fn(), fitBounds: vi.fn(), panTo: vi.fn() }),
  useMapEvents: () => null,
}))

const LAT = '13.08269812', LNG = '80.27071834'
const rec = (over: Record<string, unknown>) => ({
  id: 'r1', caseId: 'c1', attachmentId: 'p1', type: 'PHOTO_CAPTURE', latitude: LAT, longitude: LNG, accuracyM: 4.6, altitudeM: 7.2, headingDeg: 92,
  locationAt: '2026-12-19T04:29:58Z', capturedAt: '2026-12-19T04:30:00Z', receivedAt: '2026-12-19T05:00:00Z', source: 'GPS', isMock: false,
  detectedAddress: { road: 'Anna Salai', city: 'Chennai' }, confirmedAddress: null, addressState: 'DETECTED', geocodedAt: '2026-12-19T04:30:05Z',
  distanceM: 3.1, verification: 'NEARBY', engineerRemarks: null, reviewStatus: 'PENDING', createdAt: '2026-12-19T05:00:00Z',
  current: { distanceM: 3.1, verification: 'NEARBY' }, ...over,
})
const photo = (id: string, cat = 'FRONT_EXTERIOR'): Attachment => ({ id, category: 'EXTERIOR_PHOTO', photoCategory: cat, originalName: `${id}.jpg`, mimeType: 'image/jpeg', sizeBytes: 1, createdAt: '2026-12-19T05:00:00Z' })
const data: CaseLocations = {
  assigned: { latitude: '13.08280000', longitude: '80.27071800', address: '12 Anna Salai, Chennai' },
  records: [
    rec({}) as never,
    rec({ id: 'r2', attachmentId: null, type: 'ENGINEER_CONFIRMED', latitude: '13.08450000', longitude: '80.27070000', accuracyM: 4.2, verification: 'MISMATCH', current: { distanceM: 189.2, verification: 'MISMATCH' }, engineerRemarks: 'Assigned pin is on the main road' }) as never,
  ],
  summary: { photos: 2, photosWithLocation: 1, photosWithoutLocation: 1, mismatches: 1, reviewPending: 2, confirmed: true },
}

function renderTab() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(<QueryClientProvider client={qc}><LocationTab c={{ id: 'c1' } as CaseDetail} photos={[photo('p1'), photo('p2', 'KITCHEN')]} /></QueryClientProvider>)
}

beforeEach(() => {
  Object.values(apiMock).forEach((m) => m.mockReset())
  drawn.markers.length = 0
  drawn.circles.length = 0
  apiMock.blob.mockResolvedValue(new Blob(['x']))
  apiMock.get.mockImplementation(async (url: string) => {
    if (url === '/cases/c1/locations') return data
    if (url === '/config/form-definitions') return { propertyTypes: [], maps: { tileUrl: 'https://tiles.example/{z}/{x}/{y}.png', attribution: '© OpenStreetMap contributors', maxZoom: 19, subdomains: [], allowEmbed: false, geocoderConfigured: true }, catalog: { photoCategories: [{ id: 'FRONT_EXTERIOR', label: 'Front Exterior', icon: '', legacy: 'EXTERIOR_PHOTO', reportOrder: 1, subcategories: [] }, { id: 'KITCHEN', label: 'Kitchen', icon: '', legacy: 'INTERIOR_PHOTO', reportOrder: 2, subcategories: [] }], unclassified: { id: 'UNCLASSIFIED', label: 'Unclassified' } } }
    throw new Error(url)
  })
})

describe('location helpers', () => {
  it('formats 7 decimals and measures distance', () => {
    expect(fmtCoord(LAT)).toBe('13.0826981')
    expect(fmtCoord(null)).toBe('—')
    expect(haversineM(13, 80, 13.001, 80)).toBeCloseTo(111.2, 0)
  })
  it('clusters nearby points only', () => {
    const pts = [{ id: 'a', lat: 13, lng: 80 }, { id: 'b', lat: 13.0001, lng: 80.0001 }, { id: 'c', lat: 13.01, lng: 80 }]
    const cl = clusterPoints(pts, 16)
    expect(cl.map((c) => c.items.length).sort()).toEqual([1, 2])
    expect(clusterPoints(pts, 21).length).toBe(3)
  })
  it('never builds a marker without coordinates', () => {
    const m = buildMarkers({ ...data, assigned: null, records: [rec({ latitude: null, longitude: null }) as never] }, [])
    expect(m).toEqual([])
  })
})

describe('Location & Verification tab', () => {
  it('draws markers at the exact API coordinates with accuracy circles and attribution', async () => {
    renderTab()
    await waitFor(() => expect(screen.getAllByTestId('marker').length).toBe(3))
    const photoMarker = drawn.markers.find((m) => m.html.includes('data-marker="p1"'))!
    expect(photoMarker.lat).toBe(Number(LAT)) // exactly the stored value, not re-rounded
    expect(photoMarker.lng).toBe(Number(LNG))
    expect(drawn.markers.find((m) => m.html.includes('data-kind="assigned"'))).toMatchObject({ lat: 13.0828, lng: 80.270718 })
    expect(drawn.markers.find((m) => m.html.includes('data-kind="confirmed"'))!.html).toContain('#B91C1C') // mismatch ring
    expect(drawn.circles).toContainEqual({ lat: Number(LAT), lng: Number(LNG), r: 4.6 })
    expect(screen.getByTestId('tiles')).toHaveTextContent('© OpenStreetMap contributors')
    expect(screen.getByText('1 / 2')).toBeInTheDocument()
  })

  it('selecting a gallery photo shows the same coordinates; reviewing calls the API', async () => {
    apiMock.patch.mockResolvedValue({})
    renderTab()
    await userEvent.click(await screen.findByTestId('gallery-p1'))
    expect(await screen.findByText('13.0826981')).toBeInTheDocument()
    expect(screen.getByText('80.2707183')).toBeInTheDocument()
    expect(screen.getByText('±4.6 m')).toBeInTheDocument()
    expect(screen.getByText('Device GPS')).toBeInTheDocument()
    expect(screen.getByRole('link', { name: 'Open in external map' })).toHaveAttribute('href', expect.stringContaining(`mlat=${Number(LAT)}&mlon=${Number(LNG)}`))
    // The photo without GPS shows no coordinates and no marker.
    expect(within(screen.getByTestId('gallery-p2')).getByText('No GPS location')).toBeInTheDocument()
    await userEvent.type(screen.getByLabelText(/Review note/), 'Matches site')
    await userEvent.click(screen.getByRole('button', { name: 'Accept location' }))
    await waitFor(() => expect(apiMock.patch).toHaveBeenCalledWith('/locations/r1/review', { decision: 'ACCEPTED', note: 'Matches site' }))
  })

  it('shows the engineer explanation for a mismatch and filters photos without location', async () => {
    renderTab()
    await userEvent.click(await screen.findByText('Engineer confirmed', { selector: 'b' }))
    expect(await screen.findByText('Assigned pin is on the main road')).toBeInTheDocument()
    await userEvent.selectOptions(screen.getByLabelText('Location'), 'NONE')
    expect(screen.queryByTestId('gallery-p1')).toBeNull()
    expect(screen.getByTestId('gallery-p2')).toBeInTheDocument()
    expect(drawn.markers.at(-1)).toBeDefined()
    expect(screen.getAllByTestId('marker').some((m) => m.getAttribute('data-lat') === LAT)).toBe(false) // filtered photo marker removed
  })
})

describe('finance helpers', () => {
  it('previews tickets in the server format without inventing a number', async () => {
    const { ticketPreview } = await import('../lib/finance')
    expect(ticketPreview('BA', 'NAME_SEQ', 'Ramesh Kumar')).toBe('BA-RAMESHKUMAR-000001')
    expect(ticketPreview('BA', 'SEQ_ONLY', 'Ramesh')).toBe('BA-000001')
    expect(ticketPreview('BA', 'NAME_SEQ', '')).toBe('BA-000001')
  })
  it('validates finance company input like the API', async () => {
    const { validateCompany } = await import('../pages/FinanceCompaniesPage')
    const base = { name: 'Bajaj Finance', ticketPrefix: 'BA', ticketFormat: 'NAME_SEQ', displayName: '', code: '', branchName: '', contactPerson: '', email: '', phone: '', address: '', notes: '' }
    expect(validateCompany(base)).toEqual({})
    expect(Object.keys(validateCompany({ ...base, ticketPrefix: '1A', email: 'x', phone: 'ab' }))).toEqual(['ticketPrefix', 'email', 'phone'])
  })
})
