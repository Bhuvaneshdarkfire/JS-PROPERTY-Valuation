/**
 * Development seed data: one organization, one admin, three engineers and
 * sample cases in several workflow states. Idempotent (safe to re-run).
 * Never run against production.
 */
import 'dotenv/config';
import * as argon2 from 'argon2';
import { PrismaPg } from '@prisma/adapter-pg';
import { PrismaClient } from '../src/generated/prisma/client';
import { ensureDefaultCaseTypes } from '../src/case-types/case-types.service';

if (process.env.NODE_ENV === 'production') throw new Error('Refusing to seed in production');

const prisma = new PrismaClient({ adapter: new PrismaPg({ connectionString: process.env.DATABASE_URL! }) });
const password = process.env.SEED_DEFAULT_PASSWORD ?? 'ChangeMe@123';

async function main() {
  const hash = await argon2.hash(password, { type: argon2.argon2id });

  const [adminRole, engineerRole] = await Promise.all([
    prisma.role.upsert({ where: { code: 'ADMIN' }, update: {}, create: { code: 'ADMIN', name: 'Administrator', description: 'Manages engineers, cases and approvals' } }),
    prisma.role.upsert({ where: { code: 'ENGINEER' }, update: {}, create: { code: 'ENGINEER', name: 'Field Engineer', description: 'Conducts inspections and submits reports' } }),
  ]);

  const org = await prisma.organization.upsert({
    where: { code: 'DPB' },
    update: {},
    create: { name: 'DPB Technologies', code: 'DPB', address: 'Chennai, Tamil Nadu', phone: '+91 44 0000 0000', email: 'office@dpb.local' },
  });

  await ensureDefaultCaseTypes(prisma, org.id);
  const admin = await prisma.user.upsert({
    where: { email: process.env.SEED_ADMIN_EMAIL ?? 'admin@dpb.local' },
    update: {},
    create: { organizationId: org.id, roleId: adminRole.id, email: process.env.SEED_ADMIN_EMAIL ?? 'admin@dpb.local', passwordHash: hash, fullName: 'Admin User', phone: '+91 90000 00000' },
  });

  const engineers = [];
  for (const [i, name, region] of [[1, 'Arun Prakash', 'Chennai North'], [2, 'Divya Raman', 'Chennai South'], [3, 'Karthik Selvam', 'Coimbatore']] as const) {
    engineers.push(
      await prisma.user.upsert({
        where: { email: `engineer${i}@dpb.local` },
        update: {},
        create: {
          organizationId: org.id,
          roleId: engineerRole.id,
          email: `engineer${i}@dpb.local`,
          passwordHash: hash,
          fullName: name,
          phone: `+91 9000000${String(i).padStart(3, '0')}`,
          engineerProfile: { create: { organizationId: org.id, employeeCode: `ENG-00${i}`, designation: 'Field Engineer', qualification: 'B.E. Civil', region } },
        },
      }),
    );
  }

  const samples = [
    { ref: 'DPB-2026-00001', title: 'Residential house – Anna Nagar', status: 'ASSIGNED', eng: 0, city: 'Chennai', locality: 'Anna Nagar', type: 'Independent House', owner: 'R. Kumar' },
    { ref: 'DPB-2026-00002', title: 'Vacant plot – Avadi', status: 'ASSIGNED', eng: 0, city: 'Chennai', locality: 'Avadi', type: 'Vacant Plot', owner: 'S. Lakshmi' },
    { ref: 'DPB-2026-00003', title: 'Apartment flat – Velachery', status: 'IN_PROGRESS', eng: 0, city: 'Chennai', locality: 'Velachery', type: 'Apartment', owner: 'M. Ganesh' },
    { ref: 'DPB-2026-00004', title: 'Commercial shop – T. Nagar', status: 'ASSIGNED', eng: 1, city: 'Chennai', locality: 'T. Nagar', type: 'Commercial', owner: 'P. Selvi' },
    { ref: 'DPB-2026-00005', title: 'Farm land – Pollachi', status: 'NEW', eng: null, city: 'Coimbatore', locality: 'Pollachi', type: 'Agricultural Land', owner: 'K. Murugan' },
  ] as const;

  for (const s of samples) {
    const exists = await prisma.case.findUnique({ where: { organizationId_referenceNo: { organizationId: org.id, referenceNo: s.ref } } });
    if (exists) continue;
    const engineer = s.eng === null ? null : engineers[s.eng];
    await prisma.case.create({
      data: {
        organizationId: org.id,
        referenceNo: s.ref,
        title: s.title,
        clientName: 'State Bank of India',
        purpose: 'Home loan',
        status: s.status,
        createdById: admin.id,
        assignedToId: engineer?.id,
        assignedAt: engineer ? new Date() : undefined,
        dueDate: new Date(Date.now() + 7 * 86_400_000),
        property: { create: { organizationId: org.id, propertyType: s.type, addressLine1: `No. 12, Main Road`, locality: s.locality, city: s.city, state: 'Tamil Nadu', pincode: '600040', ownerName: s.owner } },
        statusHistory: {
          create: [
            { organizationId: org.id, toStatus: 'NEW', changedById: admin.id, comment: 'Seeded' },
            ...(engineer ? [{ organizationId: org.id, fromStatus: 'NEW' as const, toStatus: 'ASSIGNED' as const, changedById: admin.id, comment: `Assigned to ${engineer.fullName}` }] : []),
            ...(s.status === 'IN_PROGRESS' ? [{ organizationId: org.id, fromStatus: 'ASSIGNED' as const, toStatus: 'IN_PROGRESS' as const, changedById: engineer!.id, comment: 'Inspection started' }] : []),
          ],
        },
      },
    });
  }

  console.log(`Seeded org ${org.code}: admin=${admin.email}, engineers=${engineers.map((e) => e.email).join(', ')} (password from SEED_DEFAULT_PASSWORD)`);
}

main()
  .catch((e) => {
    console.error(e);
    process.exit(1);
  })
  .finally(() => prisma.$disconnect());
