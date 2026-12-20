import { buildReportDocument, ReportInput } from './report-document';
import { deflateSync } from 'zlib';
import { isEmbeddableImage, renderPdf } from './pdf-renderer';
import { drawingToSvg } from './drawing-svg';

const base = (): ReportInput => ({
  organization: { name: 'DPB Technologies', address: 'Chennai' },
  caseInfo: { referenceNo: 'DPB-2026-00001', title: 'House', status: 'SUBMITTED' },
  property: { propertyType: 'Independent House', addressLine1: '1 Main Rd', city: 'Chennai', ownerName: 'A. Owner', documentRefs: [{ type: 'Sale Deed', number: 'SD-1' }] },
  inspection: null,
  valuation: null,
  measurements: [{ category: 'PLOT', label: 'Plot', length: '40', width: '60', lengthUnit: 'FT', area: '2400', areaUnit: 'SQFT' }],
  drawings: [],
  photos: [],
  engineer: null,
  approval: {},
  reviewComments: [],
  versionNo: 1,
  isFinal: false,
  generatedAt: new Date('2026-12-19T10:00:00Z'),
  generatedBy: 'Admin',
});

/** Minimal valid 2×2 RGB PNG with correct CRCs. */
function makePng(): Buffer {
  const crcTable = Array.from({ length: 256 }, (_, n) => {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    return c >>> 0;
  });
  const crc = (b: Buffer) => {
    let c = 0xffffffff;
    for (const x of b) c = crcTable[(c ^ x) & 0xff] ^ (c >>> 8);
    return (c ^ 0xffffffff) >>> 0;
  };
  const chunk = (type: string, data: Buffer) => {
    const len = Buffer.alloc(4);
    len.writeUInt32BE(data.length);
    const body = Buffer.concat([Buffer.from(type), data]);
    const c = Buffer.alloc(4);
    c.writeUInt32BE(crc(body));
    return Buffer.concat([len, body, c]);
  };
  const ihdr = Buffer.from([0, 0, 0, 2, 0, 0, 0, 2, 8, 2, 0, 0, 0]);
  const raw = Buffer.from([0, 255, 0, 0, 0, 255, 0, 0, 0, 0, 255, 255, 255, 255]);
  return Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), chunk('IHDR', ihdr), chunk('IDAT', deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
}

const texts = (def: unknown) => JSON.stringify(def);

describe('report document', () => {
  it('never invents valuation figures: missing values print as a dash', () => {
    const def = buildReportDocument(base());
    const valuationTable = def.content[def.content.findIndex((c: any) => c.table?.body?.[0]?.[0]?.text === 'VALUATION') + 1];
    const values = valuationTable.table.body.map((row: any[]) => row[1].text);
    expect(values.every((v: string) => v === '—')).toBe(true);
    expect(texts(def)).not.toMatch(/Rs\. \d/);
  });

  it('prints entered values, drafts carry a watermark, finals do not', () => {
    const draft = buildReportDocument({ ...base(), valuation: { marketValue: '4500000.00', landArea: '2400', landAreaUnit: 'SQFT' } });
    expect(texts(draft)).toContain('Rs. 45,00,000.00');
    expect(texts(draft)).toContain('2,400 sq ft');
    expect(draft.watermark.text).toBe('DRAFT');
    expect(buildReportDocument({ ...base(), isFinal: true }).watermark).toBeUndefined();
  });

  it('renders the drawing as SVG with only measured labels', () => {
    const svg = drawingToSvg({
      schemaVersion: 1, unit: 'FT', scale: null, annotations: [{ id: 'a', x: 50, y: 50, text: 'North <gate>' }],
      points: [{ id: 'p1', x: 0, y: 0 }, { id: 'p2', x: 100, y: 0 }, { id: 'p3', x: 0, y: 100 }],
      segments: [{ id: 's1', a: 'p1', b: 'p2', length: 30 }, { id: 's2', a: 'p2', b: 'p3' }, { id: 's3', a: 'p3', b: 'p1' }],
      shapes: [{ id: 'b', kind: 'boundary', pointIds: ['p1', 'p2', 'p3'], closed: true, label: 'Plot' }],
    } as any)!;
    expect(svg).toContain('30 ft');
    expect(svg).toContain('North &lt;gate&gt;');
    expect(svg).not.toContain('sq ft'); // no scale, not all edges measured → no area
  });

  it('renders a valid PDF with photos and a drawing', async () => {
    const png = makePng();
    expect(isEmbeddableImage(png)).toBe(true);
    expect(isEmbeddableImage(Buffer.from('not an image'))).toBe(false);
    const pdf = await renderPdf(buildReportDocument({
      ...base(),
      photos: [{ category: 'EXTERIOR_PHOTO', caption: 'Front', image: png, mime: 'image/png' }],
      drawings: [{ name: 'Site plan', totalArea: '1600', areaUnit: 'SQFT', data: { schemaVersion: 1, unit: 'FT', scale: null, annotations: [], points: [{ id: 'p1', x: 0, y: 0 }, { id: 'p2', x: 100, y: 0 }, { id: 'p3', x: 100, y: 100 }], segments: [{ id: 's1', a: 'p1', b: 'p2', length: 40 }], shapes: [] } as any }],
    }));
    expect(pdf.subarray(0, 5).toString()).toBe('%PDF-');
    expect(pdf.length).toBeGreaterThan(5000);
  });
});
