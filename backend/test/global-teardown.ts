import { Client } from 'pg';

/** Drops only the per-run database created by global-setup (name prefix dpb_e2e_). */
export default async function globalTeardown() {
  const name = process.env.E2E_DATABASE_NAME;
  if (!name?.startsWith('dpb_e2e_') || process.env.E2E_KEEP_DB === 'true') return;
  const admin = new Client({ connectionString: process.env.DATABASE_URL! });
  await admin.connect();
  await admin.query(`DROP DATABASE IF EXISTS "${name}" WITH (FORCE)`);
  await admin.end();
}
