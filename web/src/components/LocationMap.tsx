import L from 'leaflet'
import 'leaflet/dist/leaflet.css'
import { useEffect, useMemo, useState } from 'react'
import { Circle, MapContainer, Marker, TileLayer, Tooltip, useMap, useMapEvents } from 'react-leaflet'
import { clusterPoints } from '../lib/geo'
import type { MapsConfig } from '../lib/config'

export type MarkerKind = 'assigned' | 'confirmed' | 'corrected' | 'photo' | 'imported' | 'ocr'

export interface MapMarker {
  id: string
  kind: MarkerKind
  lat: number
  lng: number
  accuracyM?: number | null
  label: string
  mismatch?: boolean
}

export const MARKER_STYLE: Record<MarkerKind, { color: string; glyph: string; name: string }> = {
  assigned: { color: '#B84A27', glyph: 'A', name: 'Assigned' },
  confirmed: { color: '#4D6B3C', glyph: 'C', name: 'Engineer confirmed' },
  corrected: { color: '#C98A2E', glyph: 'M', name: 'Manual correction' },
  photo: { color: '#1C1917', glyph: 'P', name: 'Photo (GPS camera)' },
  imported: { color: '#8A5B14', glyph: 'E', name: 'Imported (EXIF)' },
  ocr: { color: '#78716C', glyph: 'O', name: 'OCR (unverified)' },
}

const esc = (s: string) => s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!)

function icon(m: MapMarker, selected: boolean) {
  const s = MARKER_STYLE[m.kind]
  const size = selected ? 34 : 26
  const ring = m.mismatch ? '#B91C1C' : '#FFFFFF'
  return L.divIcon({
    className: 'js-marker',
    iconSize: [size, size],
    iconAnchor: [size / 2, size / 2],
    html: `<div data-marker="${esc(m.id)}" data-kind="${m.kind}" style="width:${size}px;height:${size}px;border-radius:50%;background:${s.color};border:3px solid ${ring};box-shadow:0 1px 4px #0005;color:#fff;font:700 ${selected ? 14 : 12}px/1 sans-serif;display:flex;align-items:center;justify-content:center">${s.glyph}</div>`,
  })
}

function clusterIcon(n: number) {
  return L.divIcon({
    className: 'js-cluster',
    iconSize: [34, 34],
    html: `<div data-cluster="${n}" style="width:34px;height:34px;border-radius:50%;background:#0F172ACC;border:3px solid #fff;color:#fff;font:700 13px/1 sans-serif;display:flex;align-items:center;justify-content:center">${n}</div>`,
  })
}

function FitAndFollow({ markers, selected }: { markers: MapMarker[]; selected?: string | null }) {
  const map = useMap()
  const key = markers.map((m) => m.id).join(',')
  useEffect(() => {
    if (!markers.length) return
    if (markers.length === 1) map.setView([markers[0].lat, markers[0].lng], 18)
    else map.fitBounds(L.latLngBounds(markers.map((m) => [m.lat, m.lng] as [number, number])), { padding: [40, 40], maxZoom: 19 })
  }, [key]) // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    const m = markers.find((x) => x.id === selected)
    if (m) map.panTo([m.lat, m.lng])
  }, [selected]) // eslint-disable-line react-hooks/exhaustive-deps
  return null
}

function Clustered({ markers, selected, onSelect }: { markers: MapMarker[]; selected?: string | null; onSelect: (id: string) => void }) {
  const map = useMap()
  const [zoom, setZoom] = useState(map.getZoom())
  useMapEvents({ zoomend: () => setZoom(map.getZoom()) })
  // Property points are never clustered; photo markers cluster when many are close together.
  const fixed = markers.filter((m) => m.kind === 'assigned' || m.kind === 'confirmed' || m.kind === 'corrected')
  const photos = markers.filter((m) => !fixed.includes(m))
  const clusters = useMemo(() => clusterPoints(photos, zoom), [photos, zoom])
  return (
    <>
      {[...fixed, ...photos].map((m) =>
        m.accuracyM ? <Circle key={`acc-${m.id}`} center={[m.lat, m.lng]} radius={m.accuracyM} pathOptions={{ color: MARKER_STYLE[m.kind].color, weight: 1, fillOpacity: 0.08 }} /> : null,
      )}
      {fixed.map((m) => (
        <Marker key={m.id} position={[m.lat, m.lng]} icon={icon(m, m.id === selected)} eventHandlers={{ click: () => onSelect(m.id) }}>
          <Tooltip>{m.label}</Tooltip>
        </Marker>
      ))}
      {clusters.map((c) =>
        c.items.length === 1 || c.items.some((i) => i.id === selected) ? (
          c.items.map((m) => (
            <Marker key={m.id} position={[m.lat, m.lng]} icon={icon(m, m.id === selected)} eventHandlers={{ click: () => onSelect(m.id) }}>
              <Tooltip>{m.label}</Tooltip>
            </Marker>
          ))
        ) : (
          <Marker key={`cl-${c.id}`} position={[c.lat, c.lng]} icon={clusterIcon(c.items.length)} eventHandlers={{ click: () => map.setView([c.lat, c.lng], Math.min(map.getZoom() + 2, 21)) }}>
            <Tooltip>{c.items.length} photos</Tooltip>
          </Marker>
        ),
      )}
    </>
  )
}

/** Interactive map. Only points with stored coordinates are drawn — none are invented. */
export function LocationMap({ markers, maps, selected, onSelect, height = 420 }: { markers: MapMarker[]; maps?: MapsConfig; selected?: string | null; onSelect: (id: string) => void; height?: number }) {
  const center: [number, number] = markers.length ? [markers[0].lat, markers[0].lng] : [20.5937, 78.9629]
  return (
    <div className="relative overflow-hidden rounded-lg border border-line" style={{ height }}>
      <MapContainer center={center} zoom={markers.length ? 17 : 4} maxZoom={21} style={{ height: '100%', width: '100%', background: '#F5F1E9' }} scrollWheelZoom>
        {maps?.tileUrl && <TileLayer url={maps.tileUrl} attribution={maps.attribution} maxNativeZoom={maps.maxZoom} maxZoom={21} subdomains={maps.subdomains.length ? maps.subdomains : 'abc'} />}
        <Clustered markers={markers} selected={selected} onSelect={onSelect} />
        <FitAndFollow markers={markers} selected={selected} />
      </MapContainer>
      {!maps?.tileUrl && <p className="pointer-events-none absolute left-2 top-2 z-[500] rounded bg-white/90 px-2 py-1 text-xs text-muted">Map tiles not configured — positions only</p>}
    </div>
  )
}

export function MapLegend({ kinds }: { kinds: MarkerKind[] }) {
  return (
    <div className="flex flex-wrap gap-3 text-xs text-muted">
      {kinds.map((k) => (
        <span key={k} className="flex items-center gap-1">
          <span className="inline-flex h-4 w-4 items-center justify-center rounded-full text-[9px] font-bold text-white" style={{ background: MARKER_STYLE[k].color }}>{MARKER_STYLE[k].glyph}</span>
          {MARKER_STYLE[k].name}
        </span>
      ))}
      <span className="flex items-center gap-1"><span className="inline-block h-4 w-4 rounded-full border-[3px] border-red-600" /> Mismatch</span>
    </div>
  )
}
