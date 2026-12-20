import { INestApplication } from '@nestjs/common';
import { ADMIN, api, createTestApp, login } from './helpers';
import { PrismaService } from '../src/prisma/prisma.service';

describe('Cases & workflow (e2e)', () => {
  let app: INestApplication;
  let prisma: PrismaService;
  let admin: string, eng1: string, eng2: string, eng1Id: string;

  beforeAll(async () => {
    ({ app, prisma } = await createTestApp());
    admin = (await login(app, ADMIN)).accessToken;
    const e1 = await login(app, 'engineer1@dpb.local');
    eng1 = e1.accessToken;
    eng1Id = e1.user.id;
    eng2 = (await login(app, 'engineer2@dpb.local')).accessToken;
  });
  afterAll(() => app.close());

  it('engineers only see their own cases', async () => {
    const res = await api(app, eng1).get('/cases?limit=50').expect(200);
    expect(res.body.meta.total).toBeGreaterThan(0);
    expect(res.body.data.every((c: any) => c.assignedTo?.id === eng1Id)).toBe(true);
    const other = await api(app, admin).get('/cases?search=T. Nagar').expect(200);
    await api(app, eng1).get(`/cases/${other.body.data[0].id}`).expect(404);
  });

  it('filters by status, location and search with pagination', async () => {
    const res = await api(app, admin).get('/cases?status=ASSIGNED,IN_PROGRESS&location=chennai&limit=2&page=1').expect(200);
    expect(res.body.meta).toMatchObject({ page: 1, limit: 2 });
    expect(res.body.data.length).toBeLessThanOrEqual(2);
    const s = await api(app, admin).get('/cases?search=DPB-2026-00002').expect(200);
    expect(s.body.data).toHaveLength(1);
    await api(app, admin).get('/cases?status=BOGUS').expect(400);
  });

  it('blocks engineers from admin endpoints', async () => {
    await api(app, eng1).post('/cases').send({ title: 'Nope' }).expect(403);
    await api(app, eng1).get('/engineers').expect(403);
  });

  it('runs the full lifecycle including the correction loop', async () => {
    // Create with auto reference and immediate assignment.
    const created = await api(app, admin).post('/cases').send({ title: 'E2E lifecycle case', assignedToId: eng1Id, city: 'Chennai', addressLine1: '1 Test St' }).expect(201);
    const id = created.body.id;
    expect(created.body.status).toBe('ASSIGNED');
    expect(created.body.referenceNo).toMatch(/^DPB-\d{4}-\d{5}$/);

    // Engineer cannot approve; cannot submit before starting.
    await api(app, eng1).post(`/cases/${id}/transitions`).send({ action: 'approve' }).expect(409);
    await api(app, eng1).post(`/cases/${id}/transitions`).send({ action: 'submit' }).expect(409);
    // Other engineer cannot touch it.
    await api(app, eng2).post(`/cases/${id}/transitions`).send({ action: 'start' }).expect(404);

    await api(app, eng1).post(`/cases/${id}/transitions`).send({ action: 'start' }).expect(200);

    // Submission requires completeness.
    const incomplete = await api(app, eng1).post(`/cases/${id}/transitions`).send({ action: 'submit' }).expect(422);
    expect(incomplete.body.code).toBe('INCOMPLETE_CASE');
    expect(incomplete.body.details.length).toBeGreaterThan(0);

    // Fill the minimum directly (inspection modules are covered by their own suite).
    const c = await prisma.case.findUniqueOrThrow({ where: { id } });
    await prisma.property.update({ where: { caseId: id }, data: { propertyType: 'House', ownerName: 'Owner' } });
    await prisma.inspection.create({ data: { caseId: id, organizationId: c.organizationId, engineerId: eng1Id, inspectedAt: new Date(), buildingCondition: 'Good' } });
    await prisma.measurement.create({ data: { caseId: id, organizationId: c.organizationId, category: 'PLOT', label: 'Plot', length: 40, width: 60, area: 2400 } });
    await prisma.attachment.create({
      data: { caseId: id, organizationId: c.organizationId, uploadedById: eng1Id, category: 'EXTERIOR_PHOTO', storageKey: `e2e/${id}.jpg`, originalName: 'a.jpg', mimeType: 'image/jpeg', sizeBytes: 1, checksum: 'x' },
    });
    const check = await api(app, eng1).get(`/cases/${id}/submission-check`).expect(200);
    expect(check.body).toEqual({ ready: true, problems: [] });

    await api(app, eng1).post(`/cases/${id}/transitions`).send({ action: 'submit' }).expect(200);
    await api(app, admin).post(`/cases/${id}/transitions`).send({ action: 'start_review' }).expect(200);
    await api(app, admin).post(`/cases/${id}/transitions`).send({ action: 'request_correction' }).expect(409); // comment required
    await api(app, admin).post(`/cases/${id}/transitions`).send({ action: 'request_correction', comment: 'Add rear photo' }).expect(200);

    const notes = await api(app, eng1).get('/notifications?unreadOnly=true').expect(200);
    expect(notes.body.data.some((n: any) => n.type === 'CORRECTION_REQUESTED' && n.caseId === id)).toBe(true);

    await api(app, eng1).post(`/cases/${id}/transitions`).send({ action: 'resubmit' }).expect(200);
    await api(app, admin).post(`/cases/${id}/transitions`).send({ action: 'start_review' }).expect(200);
    const approved = await api(app, admin).post(`/cases/${id}/transitions`).send({ action: 'approve' }).expect(200);
    expect(approved.body.status).toBe('APPROVED');
    expect(approved.body.approvedAt).toBeTruthy();

    const hist = await api(app, eng1).get(`/cases/${id}/history`).expect(200);
    expect(hist.body.map((h: any) => h.toStatus)).toEqual([
      'NEW', 'ASSIGNED', 'IN_PROGRESS', 'SUBMITTED', 'UNDER_REVIEW', 'CORRECTION_REQUIRED', 'RESUBMITTED', 'UNDER_REVIEW', 'APPROVED',
    ]);
    expect(hist.body.every((h: any) => h.changedBy?.id && h.createdAt)).toBe(true);

    // Approved cases are locked.
    await api(app, admin).patch(`/cases/${id}`).send({ title: 'Changed' }).expect(409);
  });

  it('rejects stale versions', async () => {
    const created = await api(app, admin).post('/cases').send({ title: 'Version test' }).expect(201);
    await api(app, admin).post(`/cases/${created.body.id}/transitions`).send({ action: 'cancel', comment: 'dup', expectedVersion: 99 }).expect(409);
  });

  it('manages engineers with workload', async () => {
    const res = await api(app, admin)
      .post('/engineers')
      .send({ email: 'new.engineer@dpb.local', fullName: 'New Engineer', password: 'Str0ng@Pass', employeeCode: 'ENG-099' })
      .expect(201);
    expect(res.body.engineerProfile.employeeCode).toBe('ENG-099');
    const list = await api(app, admin).get('/engineers?search=ENG-001').expect(200);
    expect(list.body.data[0].workload.total).toBeGreaterThan(0);
    await api(app, admin).patch(`/engineers/${res.body.id}`).send({ isActive: false }).expect(200);
    await api(app).post('/auth/login').send({ email: 'new.engineer@dpb.local', password: 'Str0ng@Pass' }).expect(401);
    await api(app, admin).post('/engineers').send({ email: 'new.engineer@dpb.local', fullName: 'Dup', password: 'Str0ng@Pass', employeeCode: 'ENG-100' }).expect(409);
  });

  it('organization settings, logo and audit log are admin-only', async () => {
    await api(app, eng1).get('/organization').expect(403);
    await api(app, eng1).get('/audit-logs').expect(403);
    const upd = await api(app, admin).patch('/organization').send({ phone: '+91 44 1234 5678', settings: { reportDisclaimer: 'Valid for 6 months.' } }).expect(200);
    expect(upd.body.settings.reportDisclaimer).toBe('Valid for 6 months.');
    expect(upd.body.logoKey).toBeUndefined();
    await api(app, admin).patch('/organization').send({ website: 'javascript:alert(1)' }).expect(400);

    const png = Buffer.from('89504E470D0A1A0A0000000D49484452000000010000000108060000001F15C4890000000D4944415478DA63F8FFFF3F0005FE02FEA7D6A4560000000049454E44AE426082', 'hex');
    await api(app, admin).post('/organization/logo').attach('file', Buffer.from('%PDF-1.4 fake'), 'x.pdf').expect(422);
    const withLogo = await api(app, admin).post('/organization/logo').attach('file', png, 'logo.png').expect(201);
    expect(withLogo.body.hasLogo).toBe(true);
    const logo = await api(app, admin).get('/organization/logo').expect(200);
    expect(logo.headers['content-type']).toBe('image/png');

    const logs = await api(app, admin).get('/audit-logs?action=organization').expect(200);
    expect(logs.body.data.map((l: { action: string }) => l.action)).toEqual(expect.arrayContaining(['organization.update', 'organization.logo']));
    expect(logs.body.meta.total).toBeGreaterThanOrEqual(2);
  });
});
