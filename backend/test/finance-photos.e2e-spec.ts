import { INestApplication } from '@nestjs/common';
import { ADMIN, api, createTestApp, login } from './helpers';
import { PrismaService } from '../src/prisma/prisma.service';

const PNG = Buffer.from('89504E470D0A1A0A0000000D49484452000000010000000108060000001F15C4890000000D4944415478DA63F8FFFF3F0005FE02FEA7D6A4560000000049454E44AE426082', 'hex');

describe('Finance companies, tickets, assignment and classified photos (e2e)', () => {
  let app: INestApplication;
  let prisma: PrismaService;
  let admin: string, eng1: string, eng2: string, eng1Id: string, eng2Id: string;
  let bajaj: string;

  beforeAll(async () => {
    ({ app, prisma } = await createTestApp());
    admin = (await login(app, ADMIN)).accessToken;
    const e1 = await login(app, 'engineer1@dpb.local');
    const e2 = await login(app, 'engineer2@dpb.local');
    [eng1, eng1Id, eng2, eng2Id] = [e1.accessToken, e1.user.id, e2.accessToken, e2.user.id];
  });
  afterAll(() => app.close());

  it('seeds no finance companies (none are created automatically)', async () => {
    const res = await api(app, admin).get('/finance-companies').expect(200);
    expect(res.body.meta.total).toBe(0);
  });

  it('suggests prefixes, enforces uniqueness and offers an alternative', async () => {
    const s = await api(app, admin).get('/finance-companies/suggest-prefix?name=Bajaj%20Finance').expect(200);
    expect(s.body).toMatchObject({ prefix: 'BA', available: true, valid: true });
    const created = await api(app, admin).post('/finance-companies').send({ name: 'Bajaj Finance', ticketPrefix: 'ba' }).expect(201);
    bajaj = created.body.id;
    expect(created.body).toMatchObject({ ticketPrefix: 'BA', ticketFormat: 'NAME_SEQ', lastTicketNo: 0, isActive: true });

    const again = await api(app, admin).get('/finance-companies/suggest-prefix?name=Bank%20of%20Baroda').expect(200);
    expect(again.body.suggested).not.toBe('BA');
    const taken = await api(app, admin).get('/finance-companies/suggest-prefix?name=Bank%20of%20Baroda&prefix=BA').expect(200);
    expect(taken.body).toMatchObject({ available: false, message: expect.stringContaining('already used') });
    expect(taken.body.alternative).toMatch(/^[A-Z][A-Z0-9]{1,3}$/);

    const dup = await api(app, admin).post('/finance-companies').send({ name: 'Bank of Baroda', ticketPrefix: 'BA' }).expect(409);
    expect(dup.body.code).toBe('PREFIX_TAKEN');
    expect(dup.body.details.suggested).toBeTruthy();
    await api(app, admin).post('/finance-companies').send({ name: 'X', ticketPrefix: '1A' }).expect(400);
    await api(app, admin).post('/finance-companies').send({ ticketPrefix: 'ZZ' }).expect(400);
    await api(app, eng1).get('/finance-companies').expect(403);
  });

  it('maps engineers and recommends the least-loaded eligible one', async () => {
    await api(app, admin).put(`/finance-companies/${bajaj}/engineers`).send({ engineerIds: [eng1Id, eng2Id] }).expect(200);
    const el = await api(app, admin).get(`/finance-companies/${bajaj}/eligible-engineers`).expect(200);
    expect(el.body.engineers).toHaveLength(2);
    const loads = el.body.engineers.map((e: any) => e.activeCases);
    expect(loads).toEqual([...loads].sort((a: number, b: number) => a - b));
    expect(el.body.recommendedId).toBe(el.body.engineers[0].id);
    // Only engineers can be mapped.
    const adminUser = await prisma.user.findFirstOrThrow({ where: { email: ADMIN } });
    await api(app, admin).put(`/finance-companies/${bajaj}/engineers`).send({ engineerIds: [adminUser.id] }).expect(400);
  });

  it('generates sequential, permanent ticket IDs atomically under concurrency', async () => {
    const results = await Promise.all(
      Array.from({ length: 12 }, (_, i) => api(app, admin).post('/cases').send({ title: `Concurrent ${i}`, financeCompanyId: bajaj, applicantName: `Ramesh Kumar ${i}` })),
    );
    expect(results.map((r) => r.status)).toEqual(Array(12).fill(201));
    const seqs = results.map((r) => r.body.ticketSeq).sort((a: number, b: number) => a - b);
    expect(seqs).toEqual(Array.from({ length: 12 }, (_, i) => i + 1));
    for (const r of results) expect(r.body.referenceNo).toMatch(/^BA-RAMESHKUMAR\d+-\d{6}$/);
    expect(new Set(results.map((r) => r.body.referenceNo)).size).toBe(12);
    const first = results.find((r) => r.body.ticketSeq === 1)!.body;
    expect(first.referenceNo).toBe(`BA-RAMESHKUMAR${first.title.split(' ')[1]}-000001`);
    expect(first.financeCompany).toMatchObject({ id: bajaj, name: 'Bajaj Finance', ticketPrefix: 'BA' });
    expect(first.clientName).toBe('Bajaj Finance');

    // Renaming the applicant does not change the ticket; the ticket itself cannot be edited.
    const renamed = await api(app, admin).patch(`/cases/${first.id}`).send({ applicantName: 'Suresh' }).expect(200);
    expect(renamed.body.referenceNo).toBe(first.referenceNo);
    expect((await api(app, admin).patch(`/cases/${first.id}`).send({ referenceNo: 'BA-HACK-000001' }).expect(409)).body.code).toBe('TICKET_LOCKED');
    // Renaming the company does not change issued tickets either; the prefix is now locked.
    await api(app, admin).patch(`/finance-companies/${bajaj}`).send({ name: 'Bajaj Finserv' }).expect(200);
    expect((await api(app, admin).get(`/cases/${first.id}`).expect(200)).body.referenceNo).toBe(first.referenceNo);
    expect((await api(app, admin).patch(`/finance-companies/${bajaj}`).send({ ticketPrefix: 'BJ' }).expect(409)).body.code).toBe('PREFIX_LOCKED');

    // A failed create (missing applicant / manual reference) does not consume a number.
    await api(app, admin).post('/cases').send({ title: 'No applicant', financeCompanyId: bajaj }).expect(400);
    await api(app, admin).post('/cases').send({ title: 'Manual ref', financeCompanyId: bajaj, applicantName: 'A B', referenceNo: 'BA-X-1' }).expect(400);
    const next = await api(app, admin).post('/cases').send({ title: 'Next', financeCompanyId: bajaj, applicantName: 'Anita' }).expect(201);
    expect(next.body.referenceNo).toBe('BA-ANITA-000013');
  });

  it('supports the privacy format and keeps sequences per company', async () => {
    const hd = await api(app, admin).post('/finance-companies').send({ name: 'HDFC Bank', ticketPrefix: 'HD', ticketFormat: 'SEQ_ONLY' }).expect(201);
    const c = await api(app, admin).post('/cases').send({ title: 'Private', financeCompanyId: hd.body.id, applicantName: 'Very Private Person' }).expect(201);
    expect(c.body.referenceNo).toBe('HD-000001');
    expect(c.body.referenceNo).not.toContain('PRIVATE');
    // Non-ASCII applicant names fall back to PREFIX-000001 style.
    const t = await api(app, admin).post('/cases').send({ title: 'Tamil', financeCompanyId: bajaj, applicantName: 'ராமேஷ்' }).expect(201);
    expect(t.body.referenceNo).toBe('BA-000014');
    // Inactive companies cannot receive new cases.
    await api(app, admin).patch(`/finance-companies/${hd.body.id}`).send({ isActive: false }).expect(200);
    expect((await api(app, admin).post('/cases').send({ title: 'Inactive', financeCompanyId: hd.body.id, applicantName: 'Z Z' }).expect(400)).body.code).toBe('FINANCE_COMPANY_INACTIVE');
  });

  it('enforces engineer eligibility in the backend and supports auto-assign', async () => {
    const solo = await api(app, admin).post('/finance-companies').send({ name: 'Solo Capital', ticketPrefix: 'SC' }).expect(201);
    await api(app, admin).put(`/finance-companies/${solo.body.id}/engineers`).send({ engineerIds: [eng1Id] }).expect(200);
    const bad = await api(app, admin).post('/cases').send({ title: 'Ineligible', financeCompanyId: solo.body.id, applicantName: 'Q R', assignedToId: eng2Id }).expect(422);
    expect(bad.body.code).toBe('ENGINEER_NOT_ELIGIBLE');

    const auto = await api(app, admin).post('/cases').send({ title: 'Auto', financeCompanyId: solo.body.id, applicantName: 'Auto Person', autoAssign: true }).expect(201);
    expect(auto.body.assignedTo.id).toBe(eng1Id);
    expect(auto.body.status).toBe('ASSIGNED');
    // Reassignment to an ineligible engineer is refused; ticket stays unchanged.
    expect((await api(app, admin).post(`/cases/${auto.body.id}/assign`).send({ engineerId: eng2Id }).expect(422)).body.code).toBe('ENGINEER_NOT_ELIGIBLE');
    // Membership never grants access to another engineer's case.
    await api(app, eng2).get(`/cases/${auto.body.id}`).expect(404);

    const empty = await api(app, admin).post('/finance-companies').send({ name: 'Empty Co', ticketPrefix: 'EC' }).expect(201);
    expect((await api(app, admin).post('/cases').send({ title: 'Nobody', financeCompanyId: empty.body.id, applicantName: 'N N', autoAssign: true }).expect(422)).body.code).toBe('NO_ELIGIBLE_ENGINEER');
    await api(app, admin).post('/cases').send({ title: 'Auto without company', autoAssign: true }).expect(400);

    // "Link & assign": the admin explicitly links an engineer while assigning (audited), in one request.
    const linked = await api(app, admin).post(`/cases/${auto.body.id}/assign`).send({ engineerId: eng2Id, linkEngineer: true }).expect(200);
    expect(linked.body.assignedTo.id).toBe(eng2Id);
    const members = await api(app, admin).get(`/finance-companies/${solo.body.id}`).expect(200);
    expect(members.body.engineers.map((e: any) => e.id).sort()).toEqual([eng1Id, eng2Id].sort());
    expect(await prisma.auditLog.count({ where: { action: 'finance_company.engineer_linked', entityId: solo.body.id } })).toBe(1);
    // Same option when creating a case for a company with nobody linked yet.
    const created = await api(app, admin).post('/cases').send({ title: 'Link on create', financeCompanyId: empty.body.id, applicantName: 'L C', assignedToId: eng1Id, linkEngineer: true }).expect(201);
    expect(created.body.assignedTo.id).toBe(eng1Id);
    // Engineers cannot use the option (assignment is admin-only).
    await api(app, eng1).post(`/cases/${created.body.id}/assign`).send({ engineerId: eng1Id, linkEngineer: true }).expect(403);

    // Legacy cases (no company) still accept any engineer and keep their DPB reference.
    const legacy = await api(app, admin).post('/cases').send({ title: 'Legacy style', assignedToId: eng2Id }).expect(201);
    expect(legacy.body.referenceNo).toMatch(/^DPB-\d{4}-\d{5}$/);
    expect(legacy.body.financeCompany).toBeNull();
  });

  it('filters cases by company and searches applicants', async () => {
    const res = await api(app, admin).get(`/cases?financeCompanyId=${bajaj}&limit=100`).expect(200);
    expect(res.body.meta.total).toBe(14);
    expect(res.body.data.every((c: any) => c.financeCompany?.id === bajaj)).toBe(true);
    const none = await api(app, admin).get('/cases?financeCompanyId=none&limit=100').expect(200);
    expect(none.body.data.every((c: any) => c.financeCompany === null)).toBe(true);
    const s = await api(app, admin).get('/cases?search=Anita').expect(200);
    expect(s.body.data.map((c: any) => c.referenceNo)).toContain('BA-ANITA-000013');
    await api(app, admin).get('/cases?financeCompanyId=bogus').expect(400);
  });

  it('dashboard filters by company and reports the distribution', async () => {
    const all = await api(app, admin).get('/dashboard/summary').expect(200);
    const row = all.body.byFinanceCompany.find((r: any) => r.financeCompanyId === bajaj);
    expect(row).toMatchObject({ name: 'Bajaj Finserv', total: 14 });
    expect(all.body.byFinanceCompany.some((r: any) => r.financeCompanyId === null && r.name === 'Unassigned Finance Company')).toBe(true);
    const f = await api(app, admin).get(`/dashboard/summary?financeCompanyId=${bajaj}`).expect(200);
    expect(f.body.totals.total).toBe(14);
    expect(f.body.engineerWorkload[0]).toHaveProperty('byCompany');
    await api(app, admin).get('/dashboard/summary?financeCompanyId=x').expect(400);
  });

  it('classifies photos, validates tags, bulk-moves, reorders and bulk-deletes', async () => {
    const c = await api(app, admin).post('/cases').send({ title: 'Photo case', financeCompanyId: bajaj, applicantName: 'Photo Person', assignedToId: eng1Id, propertyType: 'Apartment' }).expect(201);
    const id = c.body.id;
    const up = (fields: Record<string, string>) => {
      let r = api(app, eng1).post(`/cases/${id}/attachments`);
      for (const [k, v] of Object.entries(fields)) r = r.field(k, v);
      return r.attach('file', PNG, 'p.png');
    };
    const a = await up({ photoCategory: 'FRONT_EXTERIOR', photoSubcategory: 'MAIN_ENTRANCE', captureSource: 'CAMERA', gpsAccuracy: '4.5', floor: 'GROUND', sortOrder: '0' }).expect(201);
    expect(a.body).toMatchObject({ category: 'EXTERIOR_PHOTO', photoCategory: 'FRONT_EXTERIOR', photoSubcategory: 'MAIN_ENTRANCE', floor: 'GROUND', captureSource: 'CAMERA' });
    expect(a.body.capturedAt).toBeNull(); // never fabricated
    expect(a.body.latitude).toBeNull();
    const b = await up({ photoCategory: 'INTERIORS', photoSubcategory: 'KITCHEN', room: 'Main kitchen' }).expect(201);
    expect(b.body.category).toBe('INTERIOR_PHOTO');
    const legacy = await up({ category: 'SITE_PHOTO' }).expect(201);
    expect(legacy.body.photoCategory).toBeNull();

    expect((await up({ photoCategory: 'FRONT_EXTERIOR', photoSubcategory: 'KITCHEN' }).expect(400)).body.code).toBe('INVALID_PHOTO_TAG');
    expect((await up({ photoCategory: 'NOPE' }).expect(400)).body.code).toBe('INVALID_PHOTO_TAG');
    expect((await up({ photoCategory: 'INTERIORS', floor: 'MOON' }).expect(400)).body.code).toBe('INVALID_FLOOR');
    await up({ photoCategory: 'INTERIORS', category: 'DOCUMENT' }).expect(400);
    await up({}).expect(400);

    // Reclassify one; changing category drops a subcategory that no longer fits.
    const moved = await api(app, eng1).patch(`/attachments/${b.body.id}`).send({ photoCategory: 'UTILITIES' }).expect(200);
    expect(moved.body).toMatchObject({ photoCategory: 'UTILITIES', photoSubcategory: null, category: 'SITE_PHOTO' });

    // Bulk move (legacy photo becomes classified).
    const bulk = await api(app, eng1).patch(`/cases/${id}/attachments/bulk`).send({ ids: [b.body.id, legacy.body.id], photoCategory: 'DAMAGES', photoSubcategory: 'DAMPNESS', floor: 'FIRST' }).expect(200);
    expect(bulk.body.every((x: any) => x.photoCategory === 'DAMAGES' && x.photoSubcategory === 'DAMPNESS' && x.floor === 'FIRST')).toBe(true);
    await api(app, eng2).patch(`/cases/${id}/attachments/bulk`).send({ ids: [b.body.id], photoCategory: 'DAMAGES' }).expect(404);
    await api(app, admin).patch(`/cases/${id}/attachments/bulk`).send({ ids: [b.body.id], photoCategory: 'DAMAGES' }).expect(403);

    // Reorder.
    await api(app, eng1).post(`/cases/${id}/attachments/reorder`).send({ ids: [legacy.body.id, b.body.id, a.body.id] }).expect(200);
    const list = await api(app, eng1).get(`/cases/${id}/attachments`).expect(200);
    expect(list.body.map((x: any) => x.id)).toEqual([legacy.body.id, b.body.id, a.body.id]);

    // Bulk delete.
    expect((await api(app, eng1).post(`/cases/${id}/attachments/bulk-delete`).send({ ids: [legacy.body.id] }).expect(200)).body).toEqual({ deleted: 1 });
    expect((await api(app, eng1).get(`/cases/${id}/attachments`).expect(200)).body).toHaveLength(2);
  });

  it('applies photo requirements only to cases created after the rule', async () => {
    const before = await api(app, admin).post('/cases').send({ title: 'Before rule', financeCompanyId: bajaj, applicantName: 'Early Bird', assignedToId: eng1Id }).expect(201);
    await new Promise((r) => setTimeout(r, 20));
    const rule = await api(app, admin).post('/photo-requirements').send({ financeCompanyId: bajaj, categoryId: 'ROAD_ACCESS', minCount: 2 }).expect(201);
    expect(rule.body.isActive).toBe(true);
    await api(app, admin).post('/photo-requirements').send({ categoryId: 'NOT_A_CATEGORY' }).expect(400);
    await api(app, eng1).get('/photo-requirements').expect(403);
    const after = await api(app, admin).post('/cases').send({ title: 'After rule', financeCompanyId: bajaj, applicantName: 'Late Comer', assignedToId: eng1Id }).expect(201);

    const chkBefore = await api(app, eng1).get(`/cases/${before.body.id}/submission-check`).expect(200);
    expect(chkBefore.body.problems.join('\n')).not.toContain('Road & Access Way');
    expect((await api(app, eng1).get(`/cases/${before.body.id}`).expect(200)).body.photoRequirements).toEqual([]);

    const chkAfter = await api(app, eng1).get(`/cases/${after.body.id}/submission-check`).expect(200);
    expect(chkAfter.body.problems).toContain('Road & Access Way: 2 photos required (0 taken)');
    expect((await api(app, eng1).get(`/cases/${after.body.id}`).expect(200)).body.photoRequirements).toEqual([{ categoryId: 'ROAD_ACCESS', minCount: 2 }]);

    // Cases of other companies are unaffected; disabling the rule removes it.
    const other = await api(app, admin).post('/cases').send({ title: 'Other co', assignedToId: eng1Id }).expect(201);
    expect((await api(app, eng1).get(`/cases/${other.body.id}`).expect(200)).body.photoRequirements).toEqual([]);
    await api(app, admin).patch(`/photo-requirements/${rule.body.id}`).send({ isActive: false }).expect(200);
    expect((await api(app, eng1).get(`/cases/${after.body.id}`).expect(200)).body.photoRequirements).toEqual([]);
  });

  it('exposes the shared catalogue and finance data to the mobile sync pull', async () => {
    const cfg = await api(app, eng1).get('/config/form-definitions').expect(200);
    expect(cfg.body.catalog.photoCategories).toHaveLength(12);
    expect(cfg.body.catalog.symbols.map((s: any) => s.id)).toContain('north_arrow');
    const pull = await api(app, eng1).get('/sync/pull').expect(200);
    const fc = pull.body.cases.find((c: any) => c.financeCompany);
    expect(fc.financeCompany).toHaveProperty('ticketPrefix');
    expect(fc).toHaveProperty('applicantName');
    expect(fc).toHaveProperty('photoRequirements');
  });

  it('accepts v2 drawings and refuses a downgrade by an older app', async () => {
    const c = await api(app, admin).post('/cases').send({ title: 'Drawing case', assignedToId: eng1Id }).expect(201);
    const v2 = {
      schemaVersion: 2, unit: 'FT',
      points: [{ id: 'a', x: 0, y: 0 }, { id: 'b', x: 10, y: 0 }, { id: 'c', x: 10, y: 10 }],
      segments: [{ id: 's1', a: 'a', b: 'b', style: 'fence' }], annotations: [],
      shapes: [{ id: 'r', kind: 'room', pointIds: ['a', 'b', 'c'], closed: true, material: 'tile_floor' }],
      symbols: [{ id: 'y', type: 'door', x: 5, y: 5, rotation: 90, size: 3 }],
      display: { lengthUnit: 'FT_IN', areaUnit: 'SQM' },
    };
    const d = await api(app, eng1).post(`/cases/${c.body.id}/drawings`).send({ name: 'Plan', data: v2 }).expect(201);
    expect(d.body.data.symbols).toHaveLength(1);
    const v1 = { ...v2, schemaVersion: 1 } as any;
    delete v1.symbols;
    const res = await api(app, eng1).patch(`/cases/${c.body.id}/drawings/${d.body.id}`).send({ baseVersion: d.body.version, data: v1 }).expect(409);
    expect(res.body.code).toBe('DRAWING_SCHEMA_NEWER');
    await api(app, eng1).post(`/cases/${c.body.id}/drawings`).send({ name: 'Bad', data: { ...v2, symbols: [{ id: 'z', type: '<svg onload=1>', x: 0, y: 0, rotation: 0, size: 1 }] } }).expect(400);
  });
});
