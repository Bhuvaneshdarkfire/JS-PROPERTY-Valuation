import { INestApplication } from '@nestjs/common';
import { ADMIN, api, createTestApp, login } from './helpers';
import { PrismaService } from '../src/prisma/prisma.service';
import { ensureDefaultCaseTypes } from '../src/case-types/case-types.service';

describe('Case types (e2e)', () => {
  let app: INestApplication;
  let prisma: PrismaService;
  let admin: string, eng: string, engId: string, eng2: string;
  let normal: string, stage: string;

  beforeAll(async () => {
    ({ app, prisma } = await createTestApp());
    admin = (await login(app, ADMIN)).accessToken;
    const e = await login(app, 'engineer1@dpb.local');
    [eng, engId] = [e.accessToken, e.user.id];
    eng2 = (await login(app, 'engineer2@dpb.local')).accessToken;
    // The migration creates the starting types for organizations that existed at migration time;
    // the e2e database is seeded afterwards, so create them the same way bootstrap/seed do.
    const org = (await prisma.user.findFirstOrThrow({ where: { email: ADMIN } })).organizationId;
    await ensureDefaultCaseTypes(prisma, org);
    await ensureDefaultCaseTypes(prisma, org); // idempotent
  });
  afterAll(() => app.close());

  it('starts with Normal Case (default) and Stage Case', async () => {
    const res = await api(app, admin).get('/case-types').expect(200);
    expect(res.body.map((t: any) => t.name)).toEqual(['Normal Case', 'Stage Case']);
    normal = res.body[0].id;
    stage = res.body[1].id;
    expect(res.body[0]).toMatchObject({ code: 'NORMAL', isDefault: true, stages: [], caseCount: 0 });
    expect(res.body[1]).toMatchObject({ code: 'STAGE', requireStage: true });
    expect(res.body[1].stages.length).toBeGreaterThan(3);
  });

  it('only administrators manage case types', async () => {
    await api(app, eng).get('/case-types').expect(403);
    await api(app, eng).post('/case-types').send({ name: 'Hack' }).expect(403);
  });

  it('creates, customises and protects case types', async () => {
    const t = await api(app, admin).post('/case-types').send({ name: 'Re-valuation', color: '#0D9488', stages: ['Visit 1', ' visit 1 ', 'Visit 2'] }).expect(201);
    expect(t.body).toMatchObject({ code: 'RE_VALUATION', stages: ['Visit 1', 'Visit 2'], isDefault: false, sortOrder: 3 });
    await api(app, admin).post('/case-types').send({ name: 're-valuation x', code: 'RE_VALUATION' }).expect(409);
    await api(app, admin).post('/case-types').send({ name: 'Bad', requireStage: true }).expect(400);
    // Making it the default moves the flag; the old default cannot be deactivated while default.
    await api(app, admin).patch(`/case-types/${t.body.id}`).send({ isDefault: true }).expect(200);
    const list = await api(app, admin).get('/case-types').expect(200);
    expect(list.body.filter((x: any) => x.isDefault).map((x: any) => x.id)).toEqual([t.body.id]);
    await api(app, admin).patch(`/case-types/${t.body.id}`).send({ isActive: false }).expect(409);
    await api(app, admin).patch(`/case-types/${normal}`).send({ isDefault: true }).expect(200);
    await api(app, admin).delete(`/case-types/${t.body.id}`).expect(200);
    const audit = await prisma.auditLog.count({ where: { entity: 'case_type', entityId: t.body.id } });
    expect(audit).toBeGreaterThanOrEqual(3);
  });

  it('uses the default type when none is chosen and filters by type', async () => {
    const c = await api(app, admin).post('/cases').send({ title: 'Default type case' }).expect(201);
    expect(c.body.caseType).toMatchObject({ id: normal, name: 'Normal Case' });
    const s = await api(app, admin).post('/cases').send({ title: 'Stage type case', caseTypeId: stage, assignedToId: engId }).expect(201);
    expect(s.body.caseType).toMatchObject({ name: 'Stage Case', requireStage: true });
    const f = await api(app, admin).get(`/cases?caseTypeId=${stage}`).expect(200);
    expect(f.body.data.map((x: any) => x.id)).toEqual([s.body.id]);
    expect(f.body.data[0].caseType.name).toBe('Stage Case');
    const d = await api(app, admin).get('/dashboard/summary').expect(200);
    expect(d.body.byCaseType.find((x: any) => x.caseTypeId === stage)).toMatchObject({ total: 1, open: 1 });
    await api(app, admin).delete(`/case-types/${stage}`).expect(409); // in use → deactivate instead
  });

  it('inactive types cannot be used for new cases', async () => {
    const t = await api(app, admin).post('/case-types').send({ name: 'Old type', isActive: false }).expect(201);
    await api(app, admin).post('/cases').send({ title: 'Uses inactive', caseTypeId: t.body.id }).expect(422);
  });

  it('the engineer sees the type in sync and records a stage from its list', async () => {
    const pull = await api(app, eng).get('/sync/pull').expect(200);
    const sc = pull.body.cases.find((x: any) => x.title === 'Stage type case');
    expect(sc.caseType).toMatchObject({ name: 'Stage Case', requireStage: true });
    expect(sc.caseType.stages).toContain('Roof slab');

    const check1 = await api(app, eng).get(`/cases/${sc.id}/submission-check`).expect(200);
    expect(check1.body.problems).toContain('Construction stage is required for Stage Case');
    await api(app, eng).put(`/cases/${sc.id}/inspection`).send({ baseVersion: 0, constructionStage: 'Penthouse' }).expect(400);
    await api(app, eng).put(`/cases/${sc.id}/inspection`).send({ baseVersion: 0, constructionStage: 'Roof slab', stageProgress: 101 }).expect(400);
    const i = await api(app, eng).put(`/cases/${sc.id}/inspection`).send({ baseVersion: 0, constructionStage: 'Roof slab', stageProgress: 60 }).expect(200);
    expect(i.body).toMatchObject({ constructionStage: 'Roof slab', stageProgress: 60 });
    const check2 = await api(app, eng).get(`/cases/${sc.id}/submission-check`).expect(200);
    expect(check2.body.problems).not.toContain('Construction stage is required for Stage Case');
    // Another engineer cannot read the case through its type.
    await api(app, eng2).get(`/cases/${sc.id}`).expect(404);
  });
});
