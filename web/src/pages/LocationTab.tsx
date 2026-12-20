import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useMemo, useState } from 'react'
import { api, errorMessage } from '../lib/api'
import { photoCategories, photoLabel, useConfig } from '../lib/config'
import { fmtDateTime } from '../lib/format'
import { ADDRESS_STATE_LABEL, addressLine, fmtCoord, fmtDistance, fmtLatLng, SOURCE_LABEL, TYPE_LABEL, VERIFICATION_LABEL, VERIFICATION_TONE, type Address } from '../lib/geo'
import type { Attachment, CaseDetail } from '../lib/types'
import { AuthImage, openFile } from '../components/AuthImage'
import { LocationMap, MapLegend, type MapMarker, type MarkerKind } from '../components/LocationMap'
import { Badge, Button, Card, EmptyState, ErrorBox, InfoGrid, Loading, Select, Textarea, cx, toast } from '../components/ui'

export interface LocationRecord {
  id: string; caseId: string; attachmentId?: string | null; type: string
  latitude: string; longitude: string; accuracyM?: number | null; altitudeM?: number | null; headingDeg?: number | null
  locationAt?: string | null; capturedAt?: string | null; receivedAt: string; source?: string | null; isMock?: boolean | null
  detectedAddress?: Address | null; confirmedAddress?: Address | null; addressState: string; geocoder?: string | null; geocodedAt?: string | null
  distanceM?: number | null; verification?: string | null; engineerRemarks?: string | null
  reviewStatus: string; reviewNote?: string | null; reviewedAt?: string | null; correctsId?: string | null; createdAt: string
  createdBy?: { fullName: string } | null; reviewedBy?: { fullName: string } | null
  current: { distanceM: number | null; verification: string }
}
export interface CaseLocations {
  assigned: { latitude: string; longitude: string; address: string | null } | null
  records: LocationRecord[]
  summary: { photos: number; photosWithLocation: number; photosWithoutLocation: number; mismatches: number; reviewPending: number; confirmed: boolean }
}

const KIND: Record<string, MarkerKind> = { ENGINEER_CONFIRMED: 'confirmed', MANUAL_CORRECTION: 'corrected', PHOTO_CAPTURE: 'photo', IMPORTED_EXIF: 'imported', IMPORTED_OCR: 'ocr' }
const PHOTO_TYPES = ['PHOTO_CAPTURE', 'IMPORTED_EXIF', 'IMPORTED_OCR']

/** Build map markers from stored values only. Records without valid coordinates produce no marker. */
export function buildMarkers(data: CaseLocations, photos: Attachment[]): MapMarker[] {
  const out: MapMarker[] = []
  const ok = (v: unknown) => v !== null && v !== undefined && v !== '' && Number.isFinite(Number(v))
  if (data.assigned && ok(data.assigned.latitude) && ok(data.assigned.longitude))
    out.push({ id: 'assigned', kind: 'assigned', lat: Number(data.assigned.latitude), lng: Number(data.assigned.longitude), label: `Assigned · ${fmtLatLng(data.assigned.latitude, data.assigned.longitude)}` })
  const names = new Map(photos.map((p) => [p.id, p.caption ?? p.originalName]))
  for (const r of data.records) {
    if (!ok(r.latitude) || !ok(r.longitude)) continue
    const isPhoto = PHOTO_TYPES.includes(r.type)
    out.push({
      id: isPhoto && r.attachmentId ? r.attachmentId : r.id,
      kind: KIND[r.type] ?? 'photo',
      lat: Number(r.latitude),
      lng: Number(r.longitude),
      accuracyM: r.accuracyM,
      mismatch: r.current.verification === 'MISMATCH',
      label: `${isPhoto ? names.get(r.attachmentId ?? '') ?? 'Photo' : TYPE_LABEL[r.type]} · ${fmtLatLng(r.latitude, r.longitude)}${r.accuracyM ? ` ±${r.accuracyM.toFixed(1)} m` : ''}`,
    })
  }
  return out
}

export function LocationTab({ c, photos }: { c: CaseDetail; photos: Attachment[] }) {
  const cfg = useConfig()
  const q = useQuery({ queryKey: ['locations', c.id], queryFn: () => api.get<CaseLocations>(`/cases/${c.id}/locations`) })
  const [selected, setSelected] = useState<string | null>(null)
  const [cat, setCat] = useState('')
  const [verif, setVerif] = useState('')

  const recordFor = useMemo(() => {
    const m = new Map<string, LocationRecord>()
    for (const r of q.data?.records ?? []) if (r.attachmentId && PHOTO_TYPES.includes(r.type) && !m.has(r.attachmentId)) m.set(r.attachmentId, r)
    return m
  }, [q.data])

  if (q.isPending) return <Loading />
  if (q.isError) return <ErrorBox error={errorMessage(q.error)} onRetry={() => q.refetch()} />
  const data = q.data
  const visiblePhotos = photos.filter((p) => {
    if (cat && (p.photoCategory ?? '') !== cat) return false
    const r = recordFor.get(p.id)
    if (verif === 'NONE') return !r
    if (verif && r?.current.verification !== verif) return false
    return true
  })
  const shownIds = new Set(visiblePhotos.map((p) => p.id))
  const markers = buildMarkers(data, photos).filter((m) => !['photo', 'imported', 'ocr'].includes(m.kind) || shownIds.has(m.id))
  const propertyRecords = data.records.filter((r) => !PHOTO_TYPES.includes(r.type))
  const selRecord = data.records.find((r) => r.id === selected) ?? (selected ? recordFor.get(selected) : undefined)
  const selPhoto = photos.find((p) => p.id === selected)
  const kinds = Array.from(new Set(markers.map((m) => m.kind)))

  return (
    <div className="flex flex-col gap-6">
      <div className="grid gap-3 sm:grid-cols-5">
        <Stat label="Photos with GPS" value={`${data.summary.photosWithLocation} / ${data.summary.photos}`} />
        <Stat label="Without location" value={data.summary.photosWithoutLocation} tone={data.summary.photosWithoutLocation ? 'amber' : undefined} />
        <Stat label="Potential mismatches" value={data.summary.mismatches} tone={data.summary.mismatches ? 'red' : undefined} />
        <Stat label="Awaiting review" value={data.summary.reviewPending} />
        <Stat label="Engineer confirmed" value={data.summary.confirmed ? 'Yes' : 'No'} tone={data.summary.confirmed ? 'green' : 'amber'} />
      </div>
      <div className="grid gap-6 lg:grid-cols-5">
        <Card className="lg:col-span-3" title="Map" actions={<MapLegend kinds={kinds} />}>
          {markers.length ? (
            <LocationMap markers={markers} maps={cfg.data?.maps} selected={selected} onSelect={setSelected} height={460} />
          ) : (
            <EmptyState title="No coordinates recorded" message="Neither the assigned address nor any photo has stored coordinates. No marker is shown." />
          )}
          <p className="mt-2 text-xs text-muted">Coordinates are shown to 7 decimals; circles show the reported GPS accuracy. Distances are measured to the assigned point and are advisory — no case is rejected automatically.</p>
        </Card>
        <div className="flex flex-col gap-6 lg:col-span-2">
          <Card title="Property location">
            <InfoGrid rows={[
              ['Assigned coordinates', data.assigned ? fmtLatLng(data.assigned.latitude, data.assigned.longitude) : 'Not set'],
              ['Assigned address', data.assigned?.address ?? null],
            ]} />
            {propertyRecords.length === 0 && <p className="mt-3 text-sm text-muted">The engineer has not confirmed the property location yet.</p>}
            <ul className="mt-3 flex flex-col gap-2">
              {propertyRecords.map((r) => (
                <li key={r.id}>
                  <button onClick={() => setSelected(r.id)} className={cx('w-full rounded-md border p-2 text-left text-sm', selected === r.id ? 'border-teal bg-teal-light' : 'border-line')}>
                    <span className="flex items-center justify-between gap-2"><b>{TYPE_LABEL[r.type]}</b><VerificationBadge v={r.current.verification} d={r.current.distanceM} /></span>
                    <span className="font-mono text-xs">{fmtLatLng(r.latitude, r.longitude)}</span>
                    <span className="block text-xs text-muted">{r.createdBy?.fullName ?? ''} · {fmtDateTime(r.createdAt)}</span>
                  </button>
                </li>
              ))}
            </ul>
          </Card>
          {selRecord ? <RecordDetail r={selRecord} photo={selPhoto} caseId={c.id} cfgLabel={selPhoto ? photoLabel(cfg.data, selPhoto.photoCategory, selPhoto.photoSubcategory) : null} /> : selPhoto ? <NoLocation p={selPhoto} /> : (
            <Card><p className="text-sm text-muted">Select a marker or a photo to see its location details.</p></Card>
          )}
        </div>
      </div>
      <Card title={`Photo gallery (${visiblePhotos.length})`} actions={
        <div className="flex gap-2">
          <Select label="Category" value={cat} onChange={(e) => setCat(e.target.value)} placeholder="All categories" options={photoCategories(cfg.data).map((x) => ({ value: x.id, label: x.label }))} />
          <Select label="Location" value={verif} onChange={(e) => setVerif(e.target.value)} placeholder="Any" options={[...Object.entries(VERIFICATION_LABEL).map(([value, label]) => ({ value, label })), { value: 'NONE', label: 'No location' }]} />
        </div>
      }>
        {visiblePhotos.length === 0 ? <EmptyState title="No photos match" /> : (
          <div className="grid grid-cols-2 gap-3 sm:grid-cols-4 lg:grid-cols-6">
            {visiblePhotos.map((p) => {
              const r = recordFor.get(p.id)
              return (
                <button key={p.id} data-testid={`gallery-${p.id}`} onClick={() => setSelected(p.id)} className={cx('rounded-md border-2 text-left', selected === p.id ? 'border-teal' : 'border-transparent')}>
                  <AuthImage url={`/attachments/${p.id}/thumbnail`} alt={p.caption ?? p.originalName} className="aspect-[4/3] w-full rounded object-cover" />
                  <p className="mt-1 truncate text-xs">{photoLabel(cfg.data, p.photoCategory, p.photoSubcategory)}</p>
                  <p className="truncate text-xs text-muted">{r ? fmtLatLng(r.latitude, r.longitude) : 'No GPS location'}</p>
                  {r && r.current.verification !== 'NEARBY' && <VerificationBadge v={r.current.verification} d={r.current.distanceM} />}
                </button>
              )
            })}
          </div>
        )}
      </Card>
    </div>
  )
}

function Stat({ label, value, tone }: { label: string; value: React.ReactNode; tone?: 'red' | 'amber' | 'green' }) {
  return (
    <div className="rounded-lg border border-line bg-white p-3">
      <p className="text-xs text-muted">{label}</p>
      <p className={cx('text-xl font-semibold', tone === 'red' && 'text-red-600', tone === 'amber' && 'text-amber-600', tone === 'green' && 'text-green-600')}>{value}</p>
    </div>
  )
}

function VerificationBadge({ v, d }: { v: string; d: number | null }) {
  return <Badge tone={VERIFICATION_TONE[v] ?? 'slate'}>{VERIFICATION_LABEL[v] ?? v}{d != null ? ` · ${fmtDistance(d)}` : ''}</Badge>
}

function NoLocation({ p }: { p: Attachment }) {
  return (
    <Card title={p.caption ?? p.originalName}>
      <AuthImage url={`/attachments/${p.id}/thumbnail`} alt={p.originalName} className="mb-3 aspect-[4/3] w-full rounded object-cover" />
      <p className="text-sm text-muted">No GPS location was recorded for this photo, so it has no map marker.</p>
    </Card>
  )
}

function RecordDetail({ r, photo, caseId, cfgLabel }: { r: LocationRecord; photo?: Attachment; caseId: string; cfgLabel: string | null }) {
  const qc = useQueryClient()
  const [note, setNote] = useState('')
  const review = useMutation({
    mutationFn: (decision: 'ACCEPTED' | 'REJECTED') => api.patch(`/locations/${r.id}/review`, { decision, note: note.trim() || undefined }),
    onSuccess: () => {
      toast('Review saved')
      setNote('')
      qc.invalidateQueries({ queryKey: ['locations', caseId] })
    },
    onError: (e) => toast(errorMessage(e), true),
  })
  const address = r.confirmedAddress ?? r.detectedAddress
  const late = r.geocodedAt && (r.capturedAt ?? r.locationAt) ? +new Date(r.geocodedAt) - +new Date(r.capturedAt ?? r.locationAt!) > 10 * 60_000 : false
  const lat = Number(r.latitude), lng = Number(r.longitude)
  return (
    <Card title={photo ? photo.caption ?? photo.originalName : TYPE_LABEL[r.type]} actions={<VerificationBadge v={r.current.verification} d={r.current.distanceM} />}>
      {photo && (
        <button className="mb-3 block w-full" onClick={() => openFile(`/attachments/${photo.id}/content`, photo.originalName)} title="Open original">
          <AuthImage url={`/attachments/${photo.id}/thumbnail`} alt={photo.caption ?? photo.originalName} className="aspect-[4/3] w-full rounded object-cover" />
        </button>
      )}
      <InfoGrid rows={[
        ['Type', TYPE_LABEL[r.type]],
        ['Category', cfgLabel],
        ['Latitude', <span key="lat" className="font-mono">{fmtCoord(r.latitude)}</span>],
        ['Longitude', <span key="lng" className="font-mono">{fmtCoord(r.longitude)}</span>],
        ['Accuracy', r.accuracyM != null ? `±${r.accuracyM.toFixed(1)} m` : 'Not reported'],
        ['Altitude', r.altitudeM != null ? `${r.altitudeM.toFixed(1)} m` : null],
        ['Direction', r.headingDeg != null ? `${Math.round(r.headingDeg)}°` : null],
        ['Source', SOURCE_LABEL[r.source ?? ''] ?? r.source],
        ['Captured', fmtDateTime(r.capturedAt ?? r.locationAt)],
        ['Received', fmtDateTime(r.receivedAt)],
        ['Address', address ? `${addressLine(address)}${late ? ' (looked up after capture)' : ''}` : null],
        ['Address status', ADDRESS_STATE_LABEL[r.addressState]],
        ['Distance at capture', r.distanceM != null ? fmtDistance(r.distanceM) : null],
        ['Device note', r.isMock ? 'Android reported a mock-location provider (indicator only, not proof)' : null],
        ['Engineer explanation', r.engineerRemarks],
        ['Review', r.reviewStatus === 'PENDING' ? 'Pending' : `${r.reviewStatus === 'ACCEPTED' ? 'Accepted' : 'Rejected'} by ${r.reviewedBy?.fullName ?? 'admin'} · ${fmtDateTime(r.reviewedAt)}${r.reviewNote ? ` — ${r.reviewNote}` : ''}`],
      ]} />
      <div className="mt-3 flex flex-wrap gap-2">
        <a className="text-sm text-teal underline" href={`https://www.openstreetmap.org/?mlat=${lat}&mlon=${lng}#map=19/${lat}/${lng}`} target="_blank" rel="noopener noreferrer">Open in external map</a>
        <button className="text-sm text-teal underline" onClick={() => navigator.clipboard?.writeText(`${fmtCoord(lat)}, ${fmtCoord(lng)}`).then(() => toast('Coordinates copied'))}>Copy coordinates</button>
        {photo && <button className="text-sm text-teal underline" onClick={() => openFile(`/attachments/${photo.id}/stamped`, `stamped-${photo.originalName}`, true)}>Download stamped copy</button>}
      </div>
      <div className="mt-4 border-t border-line pt-3">
        <Textarea label="Review note (optional)" value={note} onChange={(e) => setNote(e.target.value)} rows={2} />
        <div className="mt-2 flex gap-2">
          <Button variant="success" loading={review.isPending && review.variables === 'ACCEPTED'} onClick={() => review.mutate('ACCEPTED')}>Accept location</Button>
          <Button variant="danger" loading={review.isPending && review.variables === 'REJECTED'} onClick={() => review.mutate('REJECTED')}>Flag as rejected</Button>
        </div>
      </div>
    </Card>
  )
}
