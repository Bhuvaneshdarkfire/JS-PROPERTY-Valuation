import http from 'http';
import { AddressInfo } from 'net';
import { canonical, classify, compassPoint, formatCoord, haversineM, istDateTime, lngLatToTile } from './geo';
import { addressLine, cleanAddress, fromNominatim } from './address';
import { GeocodingService } from './geocoding.service';
import { stampLines, stampSvg, StampInput } from './stamp.service';

describe('geo', () => {
  it('haversine matches known distances', () => {
    // 0.001° latitude ≈ 111.2 m
    expect(haversineM(13, 80, 13.001, 80)).toBeCloseTo(111.2, 0);
    // Chennai Central → Egmore ≈ 1.7 km
    expect(haversineM(13.0827, 80.2757, 13.0732, 80.2609) / 1000).toBeCloseTo(1.93, 1);
    expect(haversineM(10, 10, 10, 10)).toBe(0);
  });

  it('classifies with thresholds and accuracy, never auto-rejecting', () => {
    const t = { nearbyM: 20, reviewM: 50 };
    expect(classify(null, 5, t)).toBe('NO_REFERENCE');
    expect(classify(10, 4, t)).toBe('NEARBY');
    expect(classify(30, 4, t)).toBe('REVIEW');
    expect(classify(30, 15, t)).toBe('NEARBY'); // within GPS uncertainty
    expect(classify(80, 5, t)).toBe('MISMATCH');
    expect(classify(5, 120, t)).toBe('REVIEW'); // fix too poor to call nearby
  });

  it('formats and keeps one canonical precision', () => {
    expect(canonical(13.082698123456)).toBe('13.08269812');
    expect(formatCoord('13.08269812')).toBe('13.0826981');
    expect(formatCoord(null)).toBe('—');
    expect(compassPoint(0)).toBe('N 0°');
    expect(compassPoint(225)).toBe('SW 225°');
    expect(compassPoint(null)).toBeNull();
    expect(istDateTime(new Date('2026-12-19T04:30:00Z'))).toEqual({ date: '19 Dec 2026', time: '10:00:00 IST' });
    const t = lngLatToTile(0, 0, 1);
    expect(t).toEqual({ x: 1, y: 1 });
  });
});

describe('address', () => {
  it('maps Indian Nominatim fields and keeps only returned ones', () => {
    const a = fromNominatim({
      display_name: '12, Anna Salai, Teynampet, Chennai, Tamil Nadu, 600018, India',
      address: { house_number: '12', road: 'Anna Salai', suburb: 'Teynampet', city: 'Chennai', county: 'Mylapore Taluk', state_district: 'Chennai District', state: 'Tamil Nadu', postcode: '600018', country: 'India' },
    })!;
    expect(a).toEqual({
      doorNumber: '12', road: 'Anna Salai', locality: 'Teynampet', city: 'Chennai', subdistrict: 'Mylapore Taluk', district: 'Chennai District',
      state: 'Tamil Nadu', postcode: '600018', country: 'India', formatted: '12, Anna Salai, Teynampet, Chennai, Tamil Nadu, 600018, India',
    });
    expect(a.village).toBeUndefined();
    expect(cleanAddress({ city: ' X ', evil: '<script>', state: '' })).toEqual({ city: 'X' });
    expect(cleanAddress('nope')).toBeNull();
    expect(addressLine({ road: 'MG Road', city: 'Madurai' })).toBe('MG Road, Madurai');
  });
});

describe('geocoding service', () => {
  let server: http.Server;
  let hits: string[];
  beforeAll(async () => {
    hits = [];
    server = http.createServer((req, res) => {
      hits.push(req.url!);
      res.setHeader('Content-Type', 'application/json');
      if (req.url!.includes('lat=1.000000')) return res.end(JSON.stringify({ error: 'Unable to geocode' }));
      if (req.url!.includes('lat=2.000000')) { res.statusCode = 500; return res.end('{}'); }
      res.end(JSON.stringify({ display_name: 'Somewhere', address: { city: 'Coimbatore', state: 'Tamil Nadu' } }));
    });
    await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
    process.env.GEOCODER_URL = `http://127.0.0.1:${(server.address() as AddressInfo).port}/reverse`;
    process.env.GEOCODER_MIN_INTERVAL_MS = '0';
  });
  afterAll(() => {
    delete process.env.GEOCODER_URL;
    delete process.env.GEOCODER_MIN_INTERVAL_MS;
    server.close();
  });

  it('sends only coordinates, caches nearby lookups and reports failures', async () => {
    const g = new GeocodingService();
    const a = await g.reverse(11.01684, 76.95583);
    expect(a).toMatchObject({ address: { city: 'Coimbatore', state: 'Tamil Nadu', formatted: 'Somewhere' }, cached: false });
    const b = await g.reverse(11.016842, 76.955829); // same ~11 m cell
    expect(b.cached).toBe(true);
    expect(hits).toHaveLength(1);
    const q = new URL(hits[0], 'http://x').searchParams;
    expect([...q.keys()].sort()).toEqual(['accept-language', 'addressdetails', 'format', 'lat', 'lon', 'zoom']);
    expect((await g.reverse(1, 1)).address).toBeNull();
    await expect(g.reverse(2, 2)).rejects.toMatchObject({ response: { code: 'GEOCODER_FAILED' } });
    await expect(g.reverse(91, 0)).rejects.toMatchObject({ response: { code: 'INVALID_COORDINATES' } });
  });

  it('is unavailable (not faked) when no provider is configured', async () => {
    const url = process.env.GEOCODER_URL;
    delete process.env.GEOCODER_URL;
    const g = new GeocodingService();
    process.env.GEOCODER_URL = url;
    expect(g.configured).toBe(false);
    await expect(g.reverse(11, 77)).rejects.toMatchObject({ response: { code: 'GEOCODER_NOT_CONFIGURED' } });
  });
});

describe('address formatting', () => {
  it('builds a clean Indian address and a place headline without repeats', async () => {
    const { addressLine, placeTitle } = await import('./address');
    const a = { doorNumber: '12', road: 'Anna Salai', neighbourhood: 'Teynampet', city: 'Chennai', district: 'Chennai', state: 'Tamil Nadu', postcode: '600018', country: 'India', formatted: 'raw provider text' };
    expect(addressLine(a)).toBe('12, Anna Salai, Teynampet, Chennai, Tamil Nadu 600018, India');
    expect(placeTitle(a)).toBe('Chennai, Tamil Nadu, India');
    expect(addressLine({ formatted: 'Only raw text' })).toBe('Only raw text');
    expect(placeTitle(null)).toBeNull();
  });
});

describe('stamp', () => {
  const base: StampInput = {
    width: 2000, height: 1500, company: 'JS Valuers', ticket: 'BA-RAMESH-000001', financeCompany: 'Bajaj Finance', category: 'Front Exterior',
    latitude: '13.08269812', longitude: '80.27071834', accuracyM: 4.6, address: 'Anna Salai, Chennai', addressLate: false,
    capturedAt: new Date('2026-12-19T04:30:00Z'), headingDeg: 92, source: 'GPS', attribution: null,
  };
  it('uses the stored coordinates and IST time', () => {
    const l = stampLines(base);
    const l2 = stampLines({ ...base, place: 'Chennai, Tamil Nadu, India' });
    expect(l2[0]).toBe('Chennai, Tamil Nadu, India');
    expect(l2[1]).toBe('Anna Salai, Chennai');
    expect(l[1]).toBe('Lat 13.0826981°  Long 80.2707183°  ±5 m');
    expect(l[2]).toBe('Sat, 19 Dec 2026  10:00:00 AM IST (GMT+05:30)  ·  E 92°');
    expect(l[3]).toBe('JS Valuers  ·  BA-RAMESH-000001');
  });
  it('never invents a location or time, and labels late addresses', () => {
    const l = stampLines({ ...base, latitude: null, longitude: null, capturedAt: null, headingDeg: null, addressLate: true });
    expect(l).toContain('GPS location not available');
    expect(l.join('|')).toContain('Capture time not recorded');
    expect(l.join('|')).toContain('(address looked up after capture)');
  });
  it('escapes text and keeps the panel at the bottom', () => {
    const { svg, panelH } = stampSvg({ ...base, company: '<script>alert(1)</script>' }, 0);
    expect(svg).not.toContain('<script>');
    expect(svg).toContain('&lt;script&gt;');
    expect(panelH).toBeLessThanOrEqual(1500 * 0.4);
    const portrait = stampSvg({ ...base, width: 1200, height: 1600 }, 200);
    expect(portrait.panelH).toBeGreaterThanOrEqual(200);
  });
});
