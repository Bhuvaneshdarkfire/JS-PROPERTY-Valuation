import { INestApplication } from '@nestjs/common';
import sharp from 'sharp';
import * as reportDoc from '../src/reports/report-document';
import { ADMIN, api, createTestApp, login } from './helpers';
import { PrismaService } from '../src/prisma/prisma.service';

/** A real JPEG, so the stamp and thumbnail endpoints can decode it. */
const jpeg = (w = 640, h = 480) => sharp({ create: { width: w, height: h, channels: 3, background: '#88AACC' } }).jpeg().toBuffer();

// One captured photograph: the exact values the phone stored at shutter time (8 decimals).
const LAT = '13.08269812';
const LNG = '80.27071834';
const SHOWN = '13.0826981, 80.2707183'; // permitted display rounding (7 dp)

describe('GPS locations, verification, stamping and coordinate consistency (e2e)', () => {
  let app: INestApplication;
  let prisma: PrismaService;
  let admin: string, eng1: string, eng2: string, eng1Id: string, eng2Id: string;
  let caseId: string, photoId: string;

  beforeAll(async () => {
    ({ app, prisma } = await createTestApp());
    admin = (await login(app, ADMIN)).accessToken;
    const e1 = await login(app, 'engineer1@dpb.local');
    const e2 = await login(app, 'engineer2@dpb.local');
    [eng1, eng1Id, eng2, eng2Id] = [e1.accessToken, e1.user.id, e2.accessToken, e2.user.id];
    const c = await api(app, admin).post('/cases').send({ title: 'GPS case', assignedToId: eng1Id, city: 'Chennai', addressLine1: '12 Anna Salai' }).expect(201);
    caseId = c.body.id;
    // Administrator-provided property point ≈ 11 m north of the photo.
    await prisma.property.update({ where: { caseId }, data: { latitude: '13.082800', longitude: '80.270718' } });
    await api(app, eng1).post(`/cases/${caseId}/transitions`).send({ action: 'start' }).expect(200);
  });
  afterAll(() => app.close());

  it('serves map, geocoder and location rules in the config', async () => {
    const res = await api(app, eng1).get('/config/form-definitions').expect(200);
    expect(res.body.maps).toMatchObject({ geocoderConfigured: false, allowEmbed: false });
    expect(res.body.location).toMatchObject({ nearbyM: 20, reviewM: 50, maxFixAgeSeconds: 30, displayDecimals: 7 });
    expect(res.body.location.accuracyBands.map((b: any) => b.maxM)).toEqual([5, 10, 20, 50]);
    // No provider configured: address lookup is reported unavailable rather than faked.
    expect((await api(app, eng1).post('/geo/reverse').send({ latitude: 13.08, longitude: 80.27 }).expect(503)).body.code).toBe('GEOCODER_NOT_CONFIGURED');
    await api(app, eng1).post('/geo/reverse').send({ latitude: 95, longitude: 80 }).expect(400);
  });

  it('keeps one set of coordinates from upload → PostgreSQL → API → admin map', async () => {
    const up = await api(app, eng1)
      .post(`/cases/${caseId}/attachments`)
      .field('photoCategory', 'FRONT_EXTERIOR')
      .field('clientId', '5b4b7a52-7c1b-4a37-9b55-3f2b2f0d0001')
      .field('capturedAt', '2026-12-19T04:30:00.000Z')
      .field('latitude', LAT)
      .field('longitude', LNG)
      .field('accuracyM', '4.6')
      .field('altitudeM', '7.2')
      .field('headingDeg', '92')
      .field('locationAt', '2026-12-19T04:29:58.000Z')
      .field('locationSource', 'GPS')
      .field('isMock', 'false')
      .field('captureSource', 'CAMERA')
      .field('detectedAddress', JSON.stringify({ road: 'Anna Salai', city: 'Chennai', state: 'Tamil Nadu', bogus: 'x' }))
      .field('geocodedAt', '2026-12-19T04:30:05.000Z')
      .attach('file', await jpeg(), 'front.jpg')
      .expect(201);
    photoId = up.body.id;

    // PostgreSQL: attachment columns and the location record hold the identical canonical value.
    const att = await prisma.attachment.findUniqueOrThrow({ where: { id: photoId } });
    const rec = await prisma.locationRecord.findFirstOrThrow({ where: { attachmentId: photoId } });
    expect([att.latitude!.toString(), att.longitude!.toString()]).toEqual([LAT, LNG]);
    expect([rec.latitude.toString(), rec.longitude.toString()]).toEqual([LAT, LNG]);
    expect(rec).toMatchObject({ type: 'PHOTO_CAPTURE', source: 'GPS', isMock: false, addressState: 'DETECTED', verification: 'NEARBY' });
    expect(rec.detectedAddress).toEqual({ road: 'Anna Salai', city: 'Chennai', state: 'Tamil Nadu' });
    expect(Number(rec.distanceM)).toBeGreaterThan(10);
    expect(Number(rec.distanceM)).toBeLessThan(13);

    // API: case detail (mobile sync) and the attachment's location agree.
    const detail = await api(app, eng1).get(`/cases/${caseId}`).expect(200);
    const a = detail.body.attachments.find((x: any) => x.id === photoId);
    expect([a.latitude, a.longitude]).toEqual([LAT, LNG]);
    expect([a.locations[0].latitude, a.locations[0].longitude]).toEqual([LAT, LNG]);

    // Admin map data.
    const map = await api(app, admin).get(`/cases/${caseId}/locations`).expect(200);
    const m = map.body.records.find((r: any) => r.attachmentId === photoId);
    expect([m.latitude, m.longitude]).toEqual([LAT, LNG]);
    expect(m.attachment).toMatchObject({ photoCategory: 'FRONT_EXTERIOR', captureSource: 'CAMERA' });
    expect(m.current.verification).toBe('NEARBY');
    expect(map.body.assigned).toMatchObject({ latitude: '13.0828', longitude: '80.270718' });
    expect(map.body.summary).toMatchObject({ photos: 1, photosWithLocation: 1, photosWithoutLocation: 0 });

    // Re-sending the same upload (offline retry) creates nothing new.
    await api(app, eng1).post(`/cases/${caseId}/attachments`).field('photoCategory', 'FRONT_EXTERIOR').field('clientId', '5b4b7a52-7c1b-4a37-9b55-3f2b2f0d0001').field('latitude', LAT).field('longitude', LNG).attach('file', await jpeg(), 'front.jpg').expect(201);
    expect(await prisma.locationRecord.count({ where: { attachmentId: photoId } })).toBe(1);
  });

  it('imported photos carry only EXIF coordinates; photos without GPS get no record', async () => {
    const bad = await api(app, eng1).post(`/cases/${caseId}/attachments`).field('photoCategory', 'BOUNDARY').field('captureSource', 'GALLERY').field('latitude', '13.1').field('longitude', '80.2').attach('file', await jpeg(), 'g.jpg').expect(400);
    expect(bad.body.code).toBe('GALLERY_LOCATION_NEEDS_EXIF');
    const ok = await api(app, eng1).post(`/cases/${caseId}/attachments`).field('photoCategory', 'BOUNDARY').field('captureSource', 'GALLERY').field('locationSource', 'EXIF').field('latitude', '13.0900000').field('longitude', '80.2800000').field('capturedAt', '2026-12-18T10:00:00.000Z').attach('file', await jpeg(), 'g.jpg').expect(201);
    const r = await prisma.locationRecord.findFirstOrThrow({ where: { attachmentId: ok.body.id } });
    expect(r).toMatchObject({ type: 'IMPORTED_EXIF', source: 'EXIF', verification: 'MISMATCH', reviewStatus: 'PENDING' });
    const none = await api(app, eng1).post(`/cases/${caseId}/attachments`).field('photoCategory', 'INTERIORS').field('captureSource', 'GALLERY').attach('file', await jpeg(), 'n.jpg').expect(201);
    expect(await prisma.locationRecord.count({ where: { attachmentId: none.body.id } })).toBe(0);
    await api(app, eng1).post(`/cases/${caseId}/attachments`).field('photoCategory', 'INTERIORS').field('latitude', '91').field('longitude', '80').attach('file', await jpeg(), 'x.jpg').expect(400);
  });

  let confirmedId: string;
  it('engineer confirms the property location (idempotent), explains mismatches, corrects on the map with audit', async () => {
    const body = { type: 'ENGINEER_CONFIRMED', clientId: '5b4b7a52-7c1b-4a37-9b55-3f2b2f0d0101', latitude: 13.0835, longitude: 80.2707, accuracyM: 6.2, locationSource: 'GPS', locationAt: '2026-12-19T04:31:00.000Z' };
    const c1 = await api(app, eng1).post(`/cases/${caseId}/locations`).send(body).expect(201);
    const c2 = await api(app, eng1).post(`/cases/${caseId}/locations`).send(body).expect(201);
    expect(c2.body.id).toBe(c1.body.id);
    confirmedId = c1.body.id;
    expect(c1.body).toMatchObject({ latitude: '13.0835', verification: 'MISMATCH', reviewStatus: 'PENDING' });

    const ex = await api(app, eng1).patch(`/locations/${confirmedId}/explanation`).send({ engineerRemarks: 'Assigned pin is on the main road; plot is 80 m inside.' }).expect(200);
    expect(ex.body.engineerRemarks).toContain('80 m inside');

    const addr = await api(app, eng1).patch(`/locations/${confirmedId}/address`).send({ confirmedAddress: { doorNumber: '12', road: 'Anna Salai', city: 'Chennai' }, addressState: 'CORRECTED' }).expect(200);
    expect(addr.body).toMatchObject({ addressState: 'CORRECTED', latitude: '13.0835', longitude: '80.2707' }); // coordinates untouched
    // A late geocoder result never replaces the engineer's address.
    const late = await api(app, eng1).patch(`/locations/${confirmedId}/detected-address`).send({ addressState: 'DETECTED', detectedAddress: { city: 'Elsewhere' } }).expect(200);
    expect(late.body.confirmedAddress.city).toBe('Chennai');
    expect(late.body.detectedAddress).toBeNull();

    await api(app, eng1).post(`/cases/${caseId}/locations`).send({ type: 'MANUAL_CORRECTION', latitude: 13.0829, longitude: 80.2707 }).expect(400);
    const fix = await api(app, eng1).post(`/cases/${caseId}/locations`).send({ type: 'MANUAL_CORRECTION', latitude: 13.0829, longitude: 80.2707, correctsId: confirmedId }).expect(201);
    expect(fix.body).toMatchObject({ source: 'MAP', correctsId: confirmedId, accuracyM: null });
    // The original confirmation is preserved.
    expect((await prisma.locationRecord.findUniqueOrThrow({ where: { id: confirmedId } })).latitude.toString()).toBe('13.0835');
    const log = await prisma.auditLog.findFirst({ where: { action: 'location.correct', entityId: fix.body.id } });
    expect(log?.metadata).toMatchObject({ correctsId: confirmedId, from: { latitude: '13.0835' } });

    await api(app, admin).post(`/cases/${caseId}/locations`).send({ type: 'ENGINEER_CONFIRMED', latitude: 13, longitude: 80 }).expect(403);
    await api(app, eng1).post(`/cases/${caseId}/locations`).send({ type: 'ENGINEER_CONFIRMED', latitude: 13, longitude: 181 }).expect(400);
  });

  it('admins review; other engineers see nothing', async () => {
    await api(app, eng1).patch(`/locations/${confirmedId}/review`).send({ decision: 'ACCEPTED' }).expect(403);
    const r = await api(app, admin).patch(`/locations/${confirmedId}/review`).send({ decision: 'ACCEPTED', note: 'Verified with layout' }).expect(200);
    expect(r.body).toMatchObject({ reviewStatus: 'ACCEPTED', reviewNote: 'Verified with layout', reviewedBy: { fullName: expect.any(String) } });
    await api(app, eng2).get(`/cases/${caseId}/locations`).expect(404);
    await api(app, eng2).get(`/attachments/${photoId}/stamped`).expect(404);
    await api(app, eng2).get(`/attachments/${photoId}/thumbnail`).expect(404);
    await api(app, eng2).patch(`/locations/${confirmedId}/explanation`).send({ engineerRemarks: 'x' }).expect(404);
  });

  it('renders a stamped derivative and thumbnail without touching the original', async () => {
    const before = await prisma.attachment.findUniqueOrThrow({ where: { id: photoId } });
    const s = await api(app, admin).get(`/attachments/${photoId}/stamped`).buffer(true).parse((res, cb) => { const b: Buffer[] = []; res.on('data', (d: Buffer) => b.push(d)); res.on('end', () => cb(null, Buffer.concat(b))); }).expect(200);
    expect(s.headers['content-type']).toBe('image/jpeg');
    const meta = await sharp(s.body as Buffer).metadata();
    expect([meta.width, meta.height]).toEqual([640, 480]);
    const t = await api(app, eng1).get(`/attachments/${photoId}/thumbnail`).buffer(true).parse((res, cb) => { const b: Buffer[] = []; res.on('data', (d: Buffer) => b.push(d)); res.on('end', () => cb(null, Buffer.concat(b))); }).expect(200);
    expect((await sharp(t.body as Buffer).metadata()).width).toBe(400);
    const after = await prisma.attachment.findUniqueOrThrow({ where: { id: photoId } });
    expect(after.checksum).toBe(before.checksum);
  });

  it('PDF report shows the same coordinates (display rounding only)', async () => {
    const c = await prisma.case.findUniqueOrThrow({ where: { id: caseId } });
    await prisma.property.update({ where: { caseId }, data: { propertyType: 'House', ownerName: 'Owner' } });
    await prisma.inspection.create({ data: { caseId, organizationId: c.organizationId, engineerId: eng1Id, inspectedAt: new Date(), buildingCondition: 'Good' } });
    await prisma.measurement.create({ data: { caseId, organizationId: c.organizationId, category: 'PLOT', label: 'Plot', length: 40, width: 60, area: 2400 } });
    await api(app, eng1).post(`/cases/${caseId}/transitions`).send({ action: 'submit' }).expect(200);
    const spy = jest.spyOn(reportDoc, 'buildReportDocument');
    await api(app, admin).post(`/cases/${caseId}/reports`).expect(201);
    const input = spy.mock.calls[0][0];
    const def = JSON.stringify(spy.mock.results[0].value);
    spy.mockRestore();
    const front = input.photos.find((p) => p.photoCategory === 'FRONT_EXTERIOR')!;
    expect([String(front.latitude), String(front.longitude)]).toEqual([LAT, LNG]);
    expect(def).toContain(`${SHOWN} ±5 m`);
    // Property location section uses the latest manual correction, with its source.
    expect(input.location?.property).toMatchObject({ type: 'MANUAL_CORRECTION', source: 'MAP' });
    expect(def).toContain('13.0829000, 80.2707000');
    expect(def).toContain('Manually corrected on map');
    expect(input.location?.photoSummary).toMatchObject({ withLocation: 2, without: 1 });
  });

  it('reassignment removes the previous engineer’s access', async () => {
    const c = await api(app, admin).post('/cases').send({ title: 'Reassigned', assignedToId: eng1Id }).expect(201);
    await api(app, eng1).post(`/cases/${c.body.id}/transitions`).send({ action: 'start' }).expect(200);
    await api(app, admin).post(`/cases/${c.body.id}/assign`).send({ engineerId: eng2Id }).expect(200);
    await api(app, eng1).post(`/cases/${c.body.id}/locations`).send({ type: 'ENGINEER_CONFIRMED', latitude: 13, longitude: 80 }).expect(404);
    await api(app, eng1).get(`/cases/${c.body.id}/locations`).expect(404);
  });
});
