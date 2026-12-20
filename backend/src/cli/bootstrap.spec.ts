import { bootstrapConfig } from './bootstrap';

describe('bootstrapConfig', () => {
  it('requires an organization, a valid email and a strong password', () => {
    expect(bootstrapConfig({}).errors).toHaveLength(3);
    expect(bootstrapConfig({ BOOTSTRAP_ORG_NAME: 'DPB', BOOTSTRAP_ADMIN_EMAIL: 'a@b.in', BOOTSTRAP_ADMIN_PASSWORD: 'weak' }).errors).toEqual([expect.stringMatching(/PASSWORD/)]);
    const ok = bootstrapConfig({ BOOTSTRAP_ORG_NAME: 'DPB Technologies', BOOTSTRAP_ADMIN_EMAIL: ' Admin@DPB.in ', BOOTSTRAP_ADMIN_PASSWORD: 'Str0ng@Passw0rd' });
    expect(ok.errors).toEqual([]);
    expect(ok.email).toBe('admin@dpb.in');
    expect(ok.orgCode).toBe('DPB');
  });
});
