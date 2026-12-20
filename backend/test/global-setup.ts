import 'dotenv/config';
import { execSync } from 'child_process';
import * as path from 'path';
import { Client } from 'pg';

/**
 * Creates a fresh, uniquely named database for this e2e run, applies migrations
 * (non-destructive `migrate deploy`) and loads seed data. Existing databases are
 * never modified; global-teardown drops only the database created here.
 */
export default async function globalSetup() {
  const base = new URL(process.env.DATABASE_URL!);
  const name = `dpb_e2e_${Date.now()}_${process.pid}`;
  const admin = new Client({ connectionString: base.toString() });
  await admin.connect();
  await admin.query(`CREATE DATABASE "${name}"`);
  await admin.end();

  const url = new URL(base.toString());
  url.pathname = `/${name}`;
  process.env.E2E_DATABASE_URL = url.toString();
  process.env.E2E_DATABASE_NAME = name;

  const env = { ...process.env, DATABASE_URL: url.toString(), NODE_ENV: 'test' };
  const cwd = path.resolve(__dirname, '..');
  execSync('npx prisma migrate deploy', { cwd, env, stdio: 'pipe' });
  execSync('npx ts-node prisma/seed.ts', { cwd, env, stdio: 'pipe' });
}
