import { INestApplication } from '@nestjs/common';
import { ADMIN, api, createTestApp, login, PASSWORD } from './helpers';
import { PrismaService } from '../src/prisma/prisma.service';

describe('Auth (e2e)', () => {
  let app: INestApplication;
  let prisma: PrismaService;

  beforeAll(async () => ({ app, prisma } = await createTestApp()));
  afterAll(() => app.close());

  it('rejects bad credentials with a consistent error envelope', async () => {
    const res = await api(app).post('/auth/login').send({ email: ADMIN, password: 'wrong' }).expect(401);
    expect(res.body).toMatchObject({ statusCode: 401, code: 'UNAUTHORIZED', path: '/api/v1/auth/login' });
  });

  it('validates input', async () => {
    const res = await api(app).post('/auth/login').send({ email: 'not-an-email' }).expect(400);
    expect(res.body.code).toBe('VALIDATION_ERROR');
    expect(Array.isArray(res.body.details)).toBe(true);
  });

  it('logs in and returns the current user', async () => {
    const t = await login(app, ADMIN);
    expect(t.user.role).toBe('ADMIN');
    const me = await api(app, t.accessToken).get('/auth/me').expect(200);
    expect(me.body.email).toBe(ADMIN);
    expect(me.body.passwordHash).toBeUndefined();
  });

  it('requires a token on protected routes', async () => {
    await api(app).get('/cases').expect(401);
    await api(app, 'garbage').get('/cases').expect(401);
  });

  it('rotates refresh tokens and detects reuse', async () => {
    const t = await login(app, 'engineer3@dpb.local');
    const r1 = await api(app).post('/auth/refresh').send({ refreshToken: t.refreshToken }).expect(200);
    expect(r1.body.refreshToken).not.toBe(t.refreshToken);
    // Re-using the old token revokes the whole family, including the new token.
    await api(app).post('/auth/refresh').send({ refreshToken: t.refreshToken }).expect(401);
    await api(app).post('/auth/refresh').send({ refreshToken: r1.body.refreshToken }).expect(401);
  });

  it('logout revokes the refresh token', async () => {
    const t = await login(app, 'engineer3@dpb.local');
    await api(app).post('/auth/logout').send({ refreshToken: t.refreshToken }).expect(204);
    await api(app).post('/auth/refresh').send({ refreshToken: t.refreshToken }).expect(401);
  });

  it('password reset flow works once and invalidates sessions', async () => {
    const email = 'engineer2@dpb.local';
    const before = await login(app, email);
    // Capture the raw token by intercepting the mail service output.
    const { MailService } = await import('../src/mail/mail.service');
    const mail = app.get(MailService);
    let sent = '';
    jest.spyOn(mail, 'send').mockImplementation(async (_to, _s, text) => void (sent = text));

    await api(app).post('/auth/forgot-password').send({ email }).expect(202);
    await api(app).post('/auth/forgot-password').send({ email: 'nobody@dpb.local' }).expect(202); // no enumeration
    const token = /Reset code: (\S+)/.exec(sent)![1];

    await api(app).post('/auth/reset-password').send({ token, newPassword: 'weak' }).expect(400);
    await api(app).post('/auth/reset-password').send({ token, newPassword: 'N3w@Passw0rd' }).expect(200);
    await api(app).post('/auth/reset-password').send({ token, newPassword: 'N3w@Passw0rd' }).expect(400);
    await api(app).post('/auth/refresh').send({ refreshToken: before.refreshToken }).expect(401);
    await login(app, email, 'N3w@Passw0rd');

    // Restore seed password for other suites.
    const t = await login(app, email, 'N3w@Passw0rd');
    await api(app, t.accessToken).post('/auth/change-password').send({ currentPassword: 'N3w@Passw0rd', newPassword: PASSWORD }).expect(200);
  });

  it('locks the account after repeated failures', async () => {
    const email = 'engineer3@dpb.local';
    for (let i = 0; i < 5; i++) await api(app).post('/auth/login').send({ email, password: 'Wrong@1234' });
    const res = await api(app).post('/auth/login').send({ email, password: PASSWORD }).expect(429);
    expect(res.body.code).toBe('ACCOUNT_LOCKED');
    await prisma.user.update({ where: { email }, data: { lockedUntil: null, failedLoginCount: 0 } });
  });

  it('writes audit logs for logins', async () => {
    expect(await prisma.auditLog.count({ where: { action: 'auth.login' } })).toBeGreaterThan(0);
  });
});
