import { Injectable } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { PrismaService } from '../prisma/prisma.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { CaseStatus } from '../generated/prisma/enums';
import { Prisma } from '../generated/prisma/client';

const OPEN_EXCLUDED: CaseStatus[] = ['APPROVED', 'REJECTED', 'CANCELLED'];

const IN_REVIEW: CaseStatus[] = ['SUBMITTED', 'UNDER_REVIEW', 'RESUBMITTED'];

@Injectable()
export class DashboardService {
  constructor(private readonly prisma: PrismaService, private readonly config: ConfigService) {}

  private async statusCounts(where: Prisma.CaseWhereInput) {
    const groups = await this.prisma.case.groupBy({ by: ['status'], where, _count: { _all: true } });
    const byStatus = Object.fromEntries(Object.values(CaseStatus).map((s) => [s, 0])) as Record<CaseStatus, number>;
    for (const g of groups) byStatus[g.status] = g._count._all;
    return byStatus;
  }

  async engineer(user: AuthUser) {
    const s = await this.statusCounts({ organizationId: user.organizationId, assignedToId: user.id });
    const recent = await this.prisma.case.findMany({
      where: { assignedToId: user.id, status: { in: ['ASSIGNED', 'IN_PROGRESS', 'CORRECTION_REQUIRED'] } },
      orderBy: { assignedAt: 'desc' },
      take: 5,
      select: { id: true, referenceNo: true, title: true, status: true, priority: true, assignedAt: true, dueDate: true, property: { select: { city: true, locality: true, addressLine1: true } } },
    });
    const total = Object.values(s).reduce((a, b) => a + b, 0);
    return {
      totals: {
        assigned: total,
        pendingInspection: s.ASSIGNED,
        inProgress: s.IN_PROGRESS,
        submitted: IN_REVIEW.reduce((a, k) => a + s[k], 0),
        correctionsRequired: s.CORRECTION_REQUIRED,
        approved: s.APPROVED,
      },
      byStatus: s,
      recentAssignments: recent,
    };
  }

  /** financeCompanyId: a company id, 'none' (cases without a company) or undefined (all cases). */
  async admin(user: AuthUser, financeCompanyId?: string) {
    const org = user.organizationId;
    const fc: Prisma.CaseWhereInput = financeCompanyId === undefined ? {} : { financeCompanyId: financeCompanyId === 'none' ? null : financeCompanyId };
    const fcSql = financeCompanyId === undefined ? Prisma.empty : financeCompanyId === 'none' ? Prisma.sql` AND finance_company_id IS NULL` : Prisma.sql` AND finance_company_id = ${financeCompanyId}::uuid`;
    const s = await this.statusCounts({ organizationId: org, ...fc });
    // Days are counted in the business time zone (timestamps are stored in UTC).
    const tz = this.config.get<string>('APP_TIMEZONE') ?? 'Asia/Kolkata';
    const days = lastNDays(30, tz);
    const since = new Date(Date.now() - 31 * 86_400_000); // coarse prefilter; exact bucketing is by local day below
    const thisMonth = days[days.length - 1].slice(0, 7);

    const [approvedThisMonth, workload, engineers, created, approved] = await Promise.all([
      this.prisma.$queryRaw<{ n: bigint }[]>`SELECT count(*) AS n FROM cases WHERE organization_id = ${org}::uuid AND status = 'APPROVED' AND to_char((approved_at AT TIME ZONE 'UTC') AT TIME ZONE ${tz}, 'YYYY-MM') = ${thisMonth}${fcSql}`,
      this.prisma.case.groupBy({ by: ['assignedToId', 'status'], where: { organizationId: org, ...fc, assignedToId: { not: null }, status: { in: ['ASSIGNED', 'IN_PROGRESS', 'CORRECTION_REQUIRED', ...IN_REVIEW] } }, _count: { _all: true } }),
      this.prisma.user.findMany({ where: { organizationId: org, role: { code: 'ENGINEER' }, isActive: true }, select: { id: true, fullName: true } }),
      this.prisma.$queryRaw<{ day: string; n: bigint }[]>`SELECT to_char((created_at AT TIME ZONE 'UTC') AT TIME ZONE ${tz}, 'YYYY-MM-DD') AS day, count(*) AS n FROM cases WHERE organization_id = ${org}::uuid AND created_at >= ${since}${fcSql} GROUP BY 1`,
      this.prisma.$queryRaw<{ day: string; n: bigint }[]>`SELECT to_char((approved_at AT TIME ZONE 'UTC') AT TIME ZONE ${tz}, 'YYYY-MM-DD') AS day, count(*) AS n FROM cases WHERE organization_id = ${org}::uuid AND approved_at >= ${since}${fcSql} GROUP BY 1`,
    ]);

    const load = new Map(engineers.map((e) => [e.id, { engineerId: e.id, name: e.fullName, active: 0, inReview: 0 }]));
    for (const w of workload) {
      const row = load.get(w.assignedToId!);
      if (!row) continue;
      if (IN_REVIEW.includes(w.status)) row.inReview += w._count._all;
      else row.active += w._count._all;
    }

    const [byTypeRaw, caseTypes] = await Promise.all([
      this.prisma.case.groupBy({ by: ['caseTypeId', 'status'], where: { organizationId: org, ...fc }, _count: { _all: true } }),
      this.prisma.caseType.findMany({ where: { organizationId: org }, select: { id: true, name: true, color: true, isActive: true, sortOrder: true }, orderBy: [{ sortOrder: 'asc' }, { name: 'asc' }] }),
    ]);
    const typeDist = new Map<string, { caseTypeId: string | null; name: string; color: string | null; total: number; open: number; approved: number }>();
    for (const t of caseTypes) typeDist.set(t.id, { caseTypeId: t.id, name: t.name, color: t.color, total: 0, open: 0, approved: 0 });
    for (const g of byTypeRaw) {
      const key = g.caseTypeId ?? 'none';
      const row = typeDist.get(key) ?? typeDist.set(key, { caseTypeId: null, name: 'No case type', color: null, total: 0, open: 0, approved: 0 }).get(key)!;
      row.total += g._count._all;
      if (!OPEN_EXCLUDED.includes(g.status)) row.open += g._count._all;
      if (g.status === 'APPROVED') row.approved += g._count._all;
    }

    const [byCompanyRaw, companies, companyLoad] = await Promise.all([
      this.prisma.case.groupBy({ by: ['financeCompanyId', 'status'], where: { organizationId: org }, _count: { _all: true } }),
      this.prisma.financeCompany.findMany({ where: { organizationId: org }, select: { id: true, name: true, ticketPrefix: true, isActive: true } }),
      this.prisma.case.groupBy({ by: ['assignedToId', 'financeCompanyId'], where: { organizationId: org, ...fc, assignedToId: { not: null }, status: { in: ['ASSIGNED', 'IN_PROGRESS', 'CORRECTION_REQUIRED'] } }, _count: { _all: true } }),
    ]);
    // Distribution across finance companies (always across all companies so the chart gives context).
    const dist = new Map<string, { financeCompanyId: string | null; name: string; ticketPrefix: string | null; total: number; open: number; approved: number }>();
    for (const c of companies) dist.set(c.id, { financeCompanyId: c.id, name: c.name, ticketPrefix: c.ticketPrefix, total: 0, open: 0, approved: 0 });
    for (const g of byCompanyRaw) {
      const key = g.financeCompanyId ?? 'none';
      const row = dist.get(key) ?? dist.set(key, { financeCompanyId: null, name: 'Unassigned Finance Company', ticketPrefix: null, total: 0, open: 0, approved: 0 }).get(key)!;
      row.total += g._count._all;
      if (!OPEN_EXCLUDED.includes(g.status)) row.open += g._count._all;
      if (g.status === 'APPROVED') row.approved += g._count._all;
    }
    const names = new Map(companies.map((c) => [c.id, c.name]));
    const perEngineerCompany = new Map<string, { financeCompanyId: string | null; name: string; active: number }[]>();
    for (const g of companyLoad) {
      const list = perEngineerCompany.get(g.assignedToId!) ?? [];
      list.push({ financeCompanyId: g.financeCompanyId, name: g.financeCompanyId ? names.get(g.financeCompanyId) ?? '—' : 'Unassigned Finance Company', active: g._count._all });
      perEngineerCompany.set(g.assignedToId!, list.sort((a, b) => b.active - a.active));
    }

    const cMap = new Map(created.map((r) => [r.day, Number(r.n)]));
    const aMap = new Map(approved.map((r) => [r.day, Number(r.n)]));
    const daily = days.map((d) => ({ date: d, created: cMap.get(d) ?? 0, approved: aMap.get(d) ?? 0 }));

    return {
      totals: {
        total: Object.values(s).reduce((a, b) => a + b, 0),
        unassigned: s.NEW,
        assigned: s.ASSIGNED,
        inProgress: s.IN_PROGRESS,
        pendingReview: s.SUBMITTED + s.RESUBMITTED,
        underReview: s.UNDER_REVIEW,
        correctionsRequired: s.CORRECTION_REQUIRED,
        approved: s.APPROVED,
        approvedThisMonth: Number(approvedThisMonth[0]?.n ?? 0),
      },
      byStatus: s,
      engineerWorkload: [...load.values()].map((r) => ({ ...r, byCompany: perEngineerCompany.get(r.engineerId) ?? [] })).sort((a, b) => b.active + b.inReview - (a.active + a.inReview)),
      byFinanceCompany: [...dist.values()].filter((d) => d.total > 0 || d.financeCompanyId).sort((a, b) => b.total - a.total || a.name.localeCompare(b.name)),
      byCaseType: [...typeDist.values()].filter((d) => d.total > 0 || d.caseTypeId),
      financeCompanyId: financeCompanyId ?? null,
      daily,
    };
  }
}

/** The last n calendar days (YYYY-MM-DD) ending today, in the given IANA time zone. */
export function lastNDays(n: number, tz: string, now = new Date()): string[] {
  const fmt = new Intl.DateTimeFormat('en-CA', { timeZone: tz, year: 'numeric', month: '2-digit', day: '2-digit' });
  const today = fmt.format(now); // en-CA → YYYY-MM-DD
  const [y, m, d] = today.split('-').map(Number);
  return Array.from({ length: n }, (_, i) => new Date(Date.UTC(y, m - 1, d - (n - 1 - i))).toISOString().slice(0, 10));
}
