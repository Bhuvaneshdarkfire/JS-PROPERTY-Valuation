/**
 * Builds the pdfmake document definition for a valuation report.
 * Input is validated server-side data only; nothing is estimated or invented.
 * Missing values are printed as "—".
 */
import { BRAND_LOGO_PNG } from './brand-logo';
import { drawingToSvg } from './drawing-svg';
import { formatLatLng } from '../locations/geo';
import { DrawingDoc } from '../drawings/drawing-geometry';
import { PHOTO_CATEGORIES, UNCLASSIFIED, floorLabel, photoCategory } from '../catalog/catalog';

// Warm Studio palette: espresso ink, terracotta accent, stone text, linen rules.
const NAVY = '#1C1917', TEAL = '#B84A27', MUTED = '#57534E', BORDER = '#E4DFD5';

export interface ReportPhoto {
  caption?: string | null; category: string; image: Buffer; mime: string;
  photoCategory?: string | null; photoSubcategory?: string | null; floor?: string | null; room?: string | null;
  capturedAt?: Date | null; latitude?: unknown; longitude?: unknown;
  accuracyM?: unknown; locationSource?: string | null; locationType?: string | null;
}

/** Property location section: one record from location_records, never re-derived. */
export interface ReportLocation {
  assigned: { latitude: unknown; longitude: unknown; address: string | null } | null;
  property: {
    type: string; latitude: unknown; longitude: unknown; accuracyM?: unknown; source: string; capturedAt?: Date | null;
    address?: string | null; addressState?: string | null; verification?: string | null; distanceM?: number | null;
    engineerRemarks?: string | null; reviewStatus?: string | null; isMock?: boolean | null;
  } | null;
  photoSummary: { withLocation: number; without: number; mismatches: number };
  map?: Buffer | null;
  mapAttribution?: string | null;
}

const LOCATION_SOURCE: Record<string, string> = { GPS: 'Device GPS', NETWORK: 'Network', FUSED: 'Device (fused)', EXIF: 'Imported photo (EXIF)', OCR: 'Read from photo text (unverified)', MAP: 'Manually corrected on map', ADMIN: 'Administrator' };
const VERIFICATION: Record<string, string> = { NEARBY: 'Nearby the assigned location', REVIEW: 'Review recommended', MISMATCH: 'Potential location mismatch', NO_REFERENCE: 'No assigned location to compare' };
export const sourceLabel = (s?: string | null) => (s ? LOCATION_SOURCE[s] ?? s : '—');

/** Groups photos by catalogue category in report order; legacy photos go to "Unclassified" at the end. */
export function groupPhotos(photos: ReportPhoto[]) {
  const groups: { id: string; label: string; photos: ReportPhoto[] }[] = [];
  const order = [...PHOTO_CATEGORIES].sort((a, b) => a.reportOrder - b.reportOrder);
  for (const c of order) {
    const ps = photos.filter((p) => p.photoCategory === c.id);
    if (ps.length) groups.push({ id: c.id, label: c.label, photos: ps });
  }
  const rest = photos.filter((p) => !photoCategory(p.photoCategory));
  if (rest.length) groups.push({ id: UNCLASSIFIED.id, label: UNCLASSIFIED.label, photos: rest });
  return groups;
}

function photoCaption(ph: ReportPhoto): string {
  const cat = photoCategory(ph.photoCategory);
  const subLabel = cat?.subcategories.find((s) => s.id === ph.photoSubcategory)?.label;
  const head = cat ? subLabel ?? null : human(ph.category.replace('_PHOTO', ''));
  const where = [floorLabel(ph.floor), ph.room].filter(Boolean).join(', ');
  return [head, where || null, ph.caption].filter(Boolean).join(' – ');
}

function photoMeta(ph: ReportPhoto): string {
  const gps = ph.latitude != null && ph.longitude != null
    ? `${formatLatLng(ph.latitude, ph.longitude)}${ph.accuracyM != null ? ` ±${Math.round(Number(ph.accuracyM))} m` : ''}${ph.locationSource && ph.locationSource !== 'GPS' ? ` (${sourceLabel(ph.locationSource)})` : ''}`
    : 'No GPS location';
  return [ph.capturedAt ? dateTime(ph.capturedAt) : 'Capture time not recorded', gps].filter(Boolean).join(' · ');
}

export interface ReportInput {
  organization: { name: string; address?: string | null; phone?: string | null; email?: string | null; website?: string | null; logo?: Buffer | null; settings?: Record<string, any> };
  caseInfo: Record<string, any>;
  property: Record<string, any> | null;
  inspection: Record<string, any> | null;
  valuation: Record<string, any> | null;
  measurements: Record<string, any>[];
  drawings: { name: string; data: DrawingDoc; totalArea: any; areaUnit: string }[];
  photos: ReportPhoto[];
  location?: ReportLocation | null;
  financeCompany?: { name: string; displayName?: string | null; ticketPrefix: string; branchName?: string | null } | null;
  engineer: { fullName: string; email: string; phone?: string | null; profile?: Record<string, any> | null } | null;
  approval: { approvedBy?: string | null; approvedAt?: Date | null; submittedAt?: Date | null; reviewer?: string | null };
  reviewComments: { comment: string; author: string; createdAt: Date; section?: string | null }[];
  versionNo: number;
  isFinal: boolean;
  generatedAt: Date;
  generatedBy: string;
}

const dash = (v: unknown) => (v === null || v === undefined || v === '' ? '—' : String(v));
const num = (v: unknown, dp = 3) => {
  if (v === null || v === undefined || v === '') return '—';
  const d = Number(v);
  return Number.isFinite(d) ? d.toLocaleString('en-IN', { maximumFractionDigits: dp }) : '—';
};
const money = (v: unknown) => (v === null || v === undefined ? '—' : `Rs. ${Number(v).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`);
const date = (v: unknown) => (v ? new Date(v as string).toLocaleDateString('en-IN', { day: '2-digit', month: 'short', year: 'numeric', timeZone: 'Asia/Kolkata' }) : '—');
const dateTime = (v: unknown) => (v ? new Date(v as string).toLocaleString('en-IN', { day: '2-digit', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit', timeZone: 'Asia/Kolkata' }) : '—');
const unit = (u: unknown) => ({ FT: 'ft', M: 'm', SQFT: 'sq ft', SQM: 'sq m' } as Record<string, string>)[String(u)] ?? '';
const human = (s: unknown) => String(s ?? '').toLowerCase().split('_').map((w) => w.charAt(0).toUpperCase() + w.slice(1)).join(' ');

function section(title: string) {
  // Background fill only renders on table cells, so headings are one-cell tables.
  return { table: { widths: ['*'], body: [[{ text: title.toUpperCase(), style: 'section' }]] }, layout: 'noBorders', margin: [0, 14, 0, 6], headlineLevel: 1 };
}

function kv(rows: [string, unknown][]) {
  return {
    table: { widths: [150, '*'], body: rows.map(([k, v]) => [{ text: k, style: 'label' }, { text: dash(v), style: 'value' }]) },
    layout: { hLineColor: BORDER, vLineColor: BORDER, paddingTop: () => 4, paddingBottom: () => 4 },
  };
}

export function buildReportDocument(r: ReportInput): any {
  const c = r.caseInfo, p = r.property ?? {}, i = r.inspection ?? {}, v = r.valuation ?? {};
  const address = [p.addressLine1, p.addressLine2, p.locality, p.city, p.district, p.state, p.pincode].filter(Boolean).join(', ');
  const content: any[] = [];

  // Header
  content.push({
    columns: [
      { image: `data:image/png;base64,${(r.organization.logo ?? BRAND_LOGO_PNG).toString('base64')}`, fit: [70, 70], width: 80 },
      {
        stack: [
          { text: r.organization.name, style: 'org' },
          { text: [r.organization.address, r.organization.phone, r.organization.email, r.organization.website].filter(Boolean).join('  |  '), style: 'muted' },
        ],
      },
    ],
  });
  content.push({ canvas: [{ type: 'line', x1: 0, y1: 6, x2: 515, y2: 6, lineWidth: 1.5, lineColor: TEAL }] });
  content.push({ text: 'PROPERTY VALUATION REPORT', style: 'title', margin: [0, 12, 0, 2] });
  content.push({ text: `${r.isFinal ? 'Final report' : 'Draft for review'} · Version ${r.versionNo}`, style: 'muted', margin: [0, 0, 0, 8] });

  content.push(kv([
    [r.financeCompany ? 'Ticket ID' : 'Case reference', c.referenceNo],
    ['Title', c.title],
    ...(c.caseType?.name ? [['Case type', c.caseType.name] as [string, unknown]] : []),
    ['Finance company', r.financeCompany ? [r.financeCompany.displayName ?? r.financeCompany.name, r.financeCompany.branchName].filter(Boolean).join(', ') : 'Unassigned Finance Company'],
    ...(c.applicantName ? [['Applicant', c.applicantName] as [string, unknown]] : []),
    ...(c.financeReference ? [['Finance company reference', c.financeReference] as [string, unknown]] : []),
    ...(c.loanReference ? [['Loan reference', c.loanReference] as [string, unknown]] : []),
    ['Client / bank', c.clientName],
    ['Purpose of valuation', c.purpose],
    ['Case status', human(c.status)],
    ['Submission date', date(r.approval.submittedAt)],
  ]));

  content.push(section('Property information'));
  content.push(kv([
    ['Property type', p.propertyType],
    ['Address', address],
    ['Survey / plot no.', p.surveyNumber],
    ['Assigned coordinates', p.latitude != null ? formatLatLng(p.latitude, p.longitude) : null],
  ]));

  if (r.location) {
    const L = r.location;
    const pl = L.property;
    content.push(section('Property location'));
    const rows: [string, unknown][] = [
      ['Property address', L.assigned?.address ?? address],
      ['Confirmed coordinates', pl ? formatLatLng(pl.latitude, pl.longitude) : 'Not confirmed on site'],
      ['GPS accuracy', pl?.accuracyM != null ? `±${num(pl.accuracyM, 1)} m` : pl ? 'Not applicable' : null],
      ['Location source', pl ? sourceLabel(pl.source) : null],
      ['Captured on', pl?.capturedAt ? dateTime(pl.capturedAt) : null],
      ['Inspection date', dateTime(i.inspectedAt)],
      ['Detected / confirmed address', pl?.address ? `${pl.address}${pl.addressState ? ` (${human(pl.addressState)})` : ''}` : null],
      ['Assigned coordinates', L.assigned ? formatLatLng(L.assigned.latitude, L.assigned.longitude) : 'Not provided'],
      ['Distance from assigned location', pl?.distanceM != null ? `${num(pl.distanceM, 1)} m` : null],
      ['Verification result', pl?.verification ? VERIFICATION[pl.verification] ?? pl.verification : null],
      ['Engineer observations', pl?.engineerRemarks],
      ['Administrator review', pl?.reviewStatus ? human(pl.reviewStatus) : null],
      ['Photographs with GPS', `${L.photoSummary.withLocation} with location, ${L.photoSummary.without} without${L.photoSummary.mismatches ? `, ${L.photoSummary.mismatches} flagged for review` : ''}`],
    ];
    if (pl?.isMock) rows.push(['Device note', 'The device reported a mock-location provider at capture (indicator only).']);
    content.push(kv(rows));
    if (L.map) {
      content.push({ image: `data:image/png;base64,${L.map.toString('base64')}`, fit: [220, 220], alignment: 'center', margin: [0, 6, 0, 2] });
      if (L.mapAttribution) content.push({ text: L.mapAttribution, style: 'captionMeta' });
    }
    content.push({ text: 'Coordinates are shown to 7 decimal places; GPS accuracy is the device-reported uncertainty. Distance checks are advisory and account for accuracy.', style: 'note' });
  }

  content.push(section('Owner & document details'));
  const docs = Array.isArray(p.documentRefs) ? p.documentRefs : [];
  content.push(kv([
    ['Owner name', p.ownerName],
    ['Owner phone', p.ownerPhone],
    ['Owner address', p.ownerAddress],
    ['Ownership type', p.ownershipType],
    ...docs.map((d: any) => [String(d.type), `${d.number}${d.date ? ` dated ${date(d.date)}` : ''}${d.issuedBy ? `, ${d.issuedBy}` : ''}`] as [string, unknown]),
  ]));

  content.push(section('Engineer'));
  content.push(kv([
    ['Name', r.engineer?.fullName],
    ['Employee code', r.engineer?.profile?.employeeCode],
    ['Qualification', r.engineer?.profile?.qualification],
    ['Licence no.', r.engineer?.profile?.licenseNumber],
    ['Contact', [r.engineer?.phone, r.engineer?.email].filter(Boolean).join(' / ')],
  ]));

  content.push(section('Site inspection'));
  const floors = Array.isArray(i.floorDetails) ? i.floorDetails : [];
  content.push(kv([
    ['Inspected on', dateTime(i.inspectedAt)],
    ['Site coordinates', i.siteLatitude != null ? formatLatLng(i.siteLatitude, i.siteLongitude) : null],
    ['Construction type', i.constructionType],
    ['Building condition', i.buildingCondition],
    ...(i.constructionStage ? [['Construction stage', `${i.constructionStage}${i.stageProgress != null ? ` (${i.stageProgress}% complete, engineer's estimate)` : ''}`] as [string, unknown]] : []),
    ['Building age', i.buildingAgeYears != null ? `${i.buildingAgeYears} years` : null],
    ['Number of floors', i.numberOfFloors],
    ['Road access', [i.roadAccess, i.roadWidth != null ? `${num(i.roadWidth, 2)} ${unit(i.roadWidthUnit)} wide` : null].filter(Boolean).join(', ')],
    ['Amenities', (i.amenities ?? []).join(', ')],
    ['Surroundings', i.surroundings],
  ]));
  if (floors.length) {
    content.push({
      margin: [0, 6, 0, 0],
      table: {
        headerRows: 1,
        widths: ['*', '*', 90, '*'],
        body: [
          ['Floor', 'Use', 'Area', 'Construction / remarks'].map((h) => ({ text: h, style: 'th' })),
          ...floors.map((f: any) => [dash(f.floor), dash(f.use), f.area != null ? `${num(f.area)} ${unit(f.areaUnit)}` : '—', [f.construction, f.remarks].filter(Boolean).join(' – ') || '—']),
        ],
      },
      layout: 'lightHorizontalLines',
    });
  }

  content.push(section('Measurements'));
  content.push(
    r.measurements.length
      ? {
          table: {
            headerRows: 1,
            widths: [70, '*', 110, 90],
            body: [
              ['Category', 'Item', 'Dimensions', 'Area'].map((h) => ({ text: h, style: 'th' })),
              ...r.measurements.map((m) => [
                human(m.category),
                [m.label, m.floor ? `(${m.floor})` : null, m.remarks].filter(Boolean).join(' '),
                m.length != null ? `${num(m.length)} × ${num(m.width)}${m.height != null ? ` × ${num(m.height)}` : ''} ${unit(m.lengthUnit)}` : '—',
                m.area != null ? `${num(m.area)} ${unit(m.areaUnit)}` : '—',
              ]),
            ],
          },
          layout: 'lightHorizontalLines',
        }
      : { text: 'No measurements recorded.', style: 'muted' },
  );

  if (r.drawings.length) {
    content.push(section('Property drawings'));
    for (const d of r.drawings) {
      const svg = drawingToSvg(d.data);
      content.push({ text: `${d.name}${d.totalArea != null ? ` — total boundary area ${num(d.totalArea)} ${unit(d.areaUnit)}` : ''}`, style: 'value', margin: [0, 4, 0, 4] });
      if (svg) content.push({ svg, fit: [515, 330], alignment: 'center', margin: [0, 0, 0, 8] });
    }
    content.push({ text: 'Areas shown are computed only from measured lengths with a validated scale, manually entered areas, or fully measured triangles.', style: 'note' });
  }

  if (r.photos.length) {
    content.push(section('Photographs'));
    for (const g of groupPhotos(r.photos)) {
      content.push({ text: `${g.label} (${g.photos.length})`, style: 'groupTitle', margin: [0, 6, 0, 4] });
      const cells = g.photos.map((ph) => {
        const meta = photoMeta(ph);
        return { stack: [{ image: `data:${ph.mime};base64,${ph.image.toString('base64')}`, fit: [160, 120], alignment: 'center' }, { text: photoCaption(ph) || ' ', style: 'caption' }, ...(meta ? [{ text: meta, style: 'captionMeta' }] : [])], margin: [0, 0, 0, 8], unbreakable: true };
      });
      const rows: any[][] = [];
      for (let k = 0; k < cells.length; k += 3) rows.push([cells[k], cells[k + 1] ?? '', cells[k + 2] ?? '']);
      content.push({ table: { widths: ['*', '*', '*'], body: rows }, layout: 'noBorders' });
    }
  }

  content.push(section('Valuation'));
  content.push(kv([
    ['Land area', v.landArea != null ? `${num(v.landArea)} ${unit(v.landAreaUnit)}` : null],
    ['Land rate', v.landRate != null ? money(v.landRate) : null],
    ['Land value', v.landValue != null ? money(v.landValue) : null],
    ['Built-up area', v.buildingArea != null ? `${num(v.buildingArea)} ${unit(v.buildingAreaUnit)}` : null],
    ['Construction rate', v.buildingRate != null ? money(v.buildingRate) : null],
    ['Depreciation', v.depreciationPct != null ? `${num(v.depreciationPct, 2)} %` : null],
    ['Building value', v.buildingValue != null ? money(v.buildingValue) : null],
    ['Fair market value', v.marketValue != null ? money(v.marketValue) : null],
    ['Guideline value', v.guidelineValue != null ? money(v.guidelineValue) : null],
    ['Realizable value', v.realizableValue != null ? money(v.realizableValue) : null],
    ['Distress value', v.distressValue != null ? money(v.distressValue) : null],
  ]));
  content.push({ text: 'All valuation figures are as entered by the inspecting engineer and reviewed by the organization.', style: 'note' });

  content.push(section('Engineer remarks'));
  content.push({ text: [v.remarks, i.observations].filter(Boolean).join('\n\n') || '—', style: 'value' });

  content.push(section('Review & approval'));
  content.push(kv([
    ['Status', human(c.status)],
    ['Reviewed / approved by', r.approval.approvedBy ?? r.approval.reviewer],
    ['Approved on', date(r.approval.approvedAt)],
  ]));
  if (r.reviewComments.length) {
    content.push({ margin: [0, 6, 0, 0], ul: r.reviewComments.map((rc) => ({ text: `${date(rc.createdAt)} – ${rc.author}: ${rc.comment}`, style: 'value' })) });
  }

  const disclaimer = r.organization.settings?.reportDisclaimer;
  if (disclaimer) content.push({ text: String(disclaimer), style: 'note', margin: [0, 16, 0, 0] });

  return {
    pageSize: 'A4',
    pageMargins: [40, 40, 40, 50],
    pageBreakBefore: (node: any, following: any[]) => node.headlineLevel === 1 && following.length === 0,
    info: { title: `Valuation report ${c.referenceNo} v${r.versionNo}`, author: r.organization.name, subject: 'Property valuation report', creator: 'JS Property Valuation Platform' },
    watermark: r.isFinal ? undefined : { text: 'DRAFT', color: '#B42318', opacity: 0.08, bold: true },
    content,
    footer: (page: number, pages: number) => ({
      margin: [40, 10, 40, 0],
      columns: [
        { text: `${c.referenceNo} · v${r.versionNo} · generated ${dateTime(r.generatedAt)} by ${r.generatedBy}`, style: 'footer' },
        { text: `Page ${page} of ${pages}`, alignment: 'right', style: 'footer' },
      ],
    }),
    defaultStyle: { font: 'Roboto', fontSize: 9.5, color: '#1F2937' },
    styles: {
      org: { fontSize: 16, bold: true, color: NAVY },
      title: { fontSize: 15, bold: true, color: NAVY },
      section: { fontSize: 10, bold: true, color: '#FFFFFF', fillColor: NAVY, margin: [6, 3, 6, 3] },
      label: { color: MUTED },
      value: {},
      th: { bold: true, color: NAVY, fillColor: '#F5F1E9' },
      muted: { color: MUTED, fontSize: 8.5 },
      note: { color: MUTED, fontSize: 8, italics: true, margin: [0, 4, 0, 0] },
      caption: { fontSize: 8, color: MUTED, alignment: 'center', margin: [0, 2, 0, 0] },
      captionMeta: { fontSize: 6.5, color: MUTED, alignment: 'center' },
      groupTitle: { fontSize: 9.5, bold: true, color: TEAL },
      footer: { fontSize: 7.5, color: MUTED },
    },
  };
}
