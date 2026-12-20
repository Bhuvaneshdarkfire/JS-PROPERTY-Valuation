/**
 * Production bootstrap: creates the roles, the organization and the first
 * administrator. Contains no demo data and never overwrites an existing user.
 *
 *   docker compose run --rm api node dist/cli/bootstrap.js
 *
 * Reads BOOTSTRAP_ORG_NAME, BOOTSTRAP_ORG_CODE, BOOTSTRAP_ADMIN_EMAIL,
 * BOOTSTRAP_ADMIN_NAME and BOOTSTRAP_ADMIN_PASSWORD from the environment.
 * The password is never printed.
 */
import 'dotenv/config';
import * as argon2 from 'argon2';
import { PrismaPg } from '@prisma/adapter-pg';
import { PrismaClient } from '../generated/prisma/client';
import { ensureDefaultCaseTypes } from '../case-types/case-types.service';
import { PASSWORD_RULE } from '../auth/dto/auth.dto';

export function bootstrapConfig(env: NodeJS.ProcessEnv) {
  const errors: string[] = [];
  const orgName = env.BOOTSTRAP_ORG_NAME?.trim();
  const orgCode = (env.BOOTSTRAP_ORG_CODE ?? 'DPB').trim().toUpperCase();
  const email = env.BOOTSTRAP_ADMIN_EMAIL?.trim().toLowerCase();
  const name = env.BOOTSTRAP_ADMIN_NAME?.trim() || 'Administrator';
  const password = env.BOOTSTRAP_ADMIN_PASSWORD ?? '';
  if (!orgName) errors.push('BOOTSTRAP_ORG_NAME is required');
  if (!/^[A-Z0-9-]{2,20}$/.test(orgCode)) errors.push('BOOTSTRAP_ORG_CODE must be 2-20 letters/digits');
  if (!email || !/^\S+@\S+\.\S+$/.test(email)) errors.push('BOOTSTRAP_ADMIN_EMAIL must be a valid email');
  if (!PASSWORD_RULE.test(password)) errors.push('BOOTSTRAP_ADMIN_PASSWORD must have 8+ characters with upper, lower, digit and symbol');
  return { errors, orgName: orgName!, orgCode, email: email!, name, password };
}

async function main() {
  const cfg = bootstrapConfig(process.env);
  if (cfg.errors.length) {
    console.error(`Bootstrap aborted:\n - ${cfg.errors.join('\n - ')}`);
    process.exit(1);
  }
  const prisma = new PrismaClient({ adapter: new PrismaPg({ connectionString: process.env.DATABASE_URL! }) });
  try {
    const adminRole = await prisma.role.upsert({ where: { code: 'ADMIN' }, update: {}, create: { code: 'ADMIN', name: 'Administrator', description: 'Manages engineers, cases and approvals' } });
    await prisma.role.upsert({ where: { code: 'ENGINEER' }, update: {}, create: { code: 'ENGINEER', name: 'Field Engineer', description: 'Conducts inspections and submits reports' } });
    const org = await prisma.organization.upsert({ where: { code: cfg.orgCode }, update: {}, create: { name: cfg.orgName, code: cfg.orgCode } });
    await ensureDefaultCaseTypes(prisma, org.id); // Normal Case + Stage Case, only if the organization has no types yet
    const existing = await prisma.user.findUnique({ where: { email: cfg.email } });
    if (existing) {
      console.log(`User ${cfg.email} already exists; nothing changed.`);
      return;
    }
    await prisma.user.create({
      data: { organizationId: org.id, roleId: adminRole.id, email: cfg.email, fullName: cfg.name, passwordHash: await argon2.hash(cfg.password, { type: argon2.argon2id }) },
    });
    console.log(`Created organization ${org.code} and administrator ${cfg.email}. Remove BOOTSTRAP_ADMIN_PASSWORD from the environment now.`);
  } finally {
    await prisma.$disconnect();
  }
}

if (require.main === module) {
  main().catch((e) => {
    console.error(e instanceof Error ? e.message : e);
    process.exit(1);
  });
}
