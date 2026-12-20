import { HttpStatus, Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { AuditService } from '../audit/audit.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { AppError } from '../common/utils/errors';
import { paginate } from '../common/dto/pagination.dto';
import { Prisma } from '../generated/prisma/client';
import { CaseStatus, TicketFormat } from '../generated/prisma/enums';
import { photoCategory } from '../catalog/catalog';
import { CreateFinanceCompanyDto, FinanceCompanyQueryDto, PhotoRequirementDto, SuggestPrefixQueryDto, UpdateFinanceCompanyDto, UpdatePhotoRequirementDto } from './dto/finance-company.dto';
import { formatTicket, normalizePrefix, PREFIX_PATTERN, suggestPrefix } from './ticket';

/** Statuses that count towards an engineer's current workload. */
export const ACTIVE_WORK: CaseStatus[] = ['ASSIGNED', 'IN_PROGRESS', 'CORRECTION_REQUIRED'];

@Injectable()
export class FinanceCompaniesService {
  constructor(private readonly prisma: PrismaService, private readonly audit: AuditService) {}

  // ───────────── Companies ─────────────

  async list(admin: AuthUser, q: FinanceCompanyQueryDto) {
    const where: Prisma.FinanceCompanyWhereInput = { organizationId: admin.organizationId };
    if (q.isActive !== undefined) where.isActive = q.isActive;
    if (q.search) {
      const s = { contains: q.search, mode: 'insensitive' as const };
      where.OR = [{ name: s }, { displayName: s }, { code: s }, { ticketPrefix: s }, { branchName: s }];
    }
    const [rows, total] = await Promise.all([
      this.prisma.financeCompany.findMany({
        where,
        orderBy: [{ name: q.order === 'desc' ? 'desc' : 'asc' }, { id: 'asc' }],
        skip: (q.page - 1) * q.limit,
        take: q.limit,
        include: { _count: { select: { cases: true, engineers: true } } },
      }),
      this.prisma.financeCompany.count({ where }),
    ]);
    const active = await this.prisma.case.groupBy({ by: ['financeCompanyId'], where: { financeCompanyId: { in: rows.map((r) => r.id) }, status: { notIn: ['APPROVED', 'REJECTED', 'CANCELLED'] } }, _count: { _all: true } });
    const activeBy = new Map(active.map((a) => [a.financeCompanyId, a._count._all]));
    return paginate(rows.map((r) => ({ ...r, openCases: activeBy.get(r.id) ?? 0 })), total, q);
  }

  /** Small list for dropdowns and filters (all companies, active first). */
  async options(user: AuthUser) {
    return this.prisma.financeCompany.findMany({
      where: { organizationId: user.organizationId },
      orderBy: [{ isActive: 'desc' }, { name: 'asc' }],
      select: { id: true, name: true, displayName: true, ticketPrefix: true, ticketFormat: true, isActive: true },
    });
  }

  async get(admin: AuthUser, id: string) {
    const c = await this.prisma.financeCompany.findFirst({
      where: { id, organizationId: admin.organizationId },
      include: {
        _count: { select: { cases: true } },
        engineers: { include: { user: { select: { id: true, fullName: true, email: true, isActive: true } } }, orderBy: { createdAt: 'asc' } },
      },
    });
    if (!c) throw new NotFoundException('Finance company not found');
    return { ...c, engineers: c.engineers.map((e) => e.user) };
  }

  async suggest(admin: AuthUser, q: SuggestPrefixQueryDto) {
    const taken = await this.takenPrefixes(admin.organizationId, q.excludeId);
    const s = suggestPrefix(q.name, taken);
    const prefix = q.prefix ? normalizePrefix(q.prefix) : s.suggested;
    const valid = !!prefix && PREFIX_PATTERN.test(prefix);
    const available = valid && !taken.has(prefix!);
    return {
      prefix,
      valid,
      available,
      suggested: s.suggested,
      alternative: available ? s.suggested === prefix ? s.alternative : s.suggested : s.suggested,
      message: !valid ? 'Prefix must be 2–4 letters or digits and start with a letter' : available ? null : `Prefix ${prefix} is already used by another finance company`,
    };
  }

  async create(admin: AuthUser, dto: CreateFinanceCompanyDto) {
    await this.assertPrefixFree(admin.organizationId, dto.name, dto.ticketPrefix);
    const row = await this.prisma.financeCompany.create({ data: { ...dto, organizationId: admin.organizationId } });
    await this.audit.log({ organizationId: admin.organizationId, userId: admin.id, action: 'finance_company.create', entity: 'finance_company', entityId: row.id, metadata: { prefix: row.ticketPrefix } });
    return row;
  }

  async update(admin: AuthUser, id: string, dto: UpdateFinanceCompanyDto) {
    const c = await this.get(admin, id);
    if (dto.ticketPrefix && dto.ticketPrefix !== c.ticketPrefix) {
      // Issued tickets embed the prefix; changing it later could collide with another company's tickets.
      if (c.lastTicketNo > 0) throw new AppError(HttpStatus.CONFLICT, 'PREFIX_LOCKED', `Prefix ${c.ticketPrefix} is locked because ticket IDs have already been issued`);
      await this.assertPrefixFree(admin.organizationId, dto.name ?? c.name, dto.ticketPrefix, id);
    }
    const row = await this.prisma.financeCompany.update({ where: { id }, data: dto });
    await this.audit.log({ organizationId: admin.organizationId, userId: admin.id, action: 'finance_company.update', entity: 'finance_company', entityId: id, metadata: { fields: Object.keys(dto) } });
    return row;
  }

  async setEngineers(admin: AuthUser, id: string, engineerIds: string[]) {
    await this.get(admin, id);
    const ids = [...new Set(engineerIds)];
    const valid = await this.prisma.user.count({ where: { id: { in: ids }, organizationId: admin.organizationId, role: { code: 'ENGINEER' } } });
    if (valid !== ids.length) throw new AppError(HttpStatus.BAD_REQUEST, 'INVALID_ENGINEER', 'One or more engineers were not found');
    await this.prisma.$transaction([
      this.prisma.financeCompanyEngineer.deleteMany({ where: { financeCompanyId: id, userId: { notIn: ids } } }),
      this.prisma.financeCompanyEngineer.createMany({ data: ids.map((userId) => ({ financeCompanyId: id, userId })), skipDuplicates: true }),
    ]);
    await this.audit.log({ organizationId: admin.organizationId, userId: admin.id, action: 'finance_company.engineers', entity: 'finance_company', entityId: id, metadata: { count: ids.length } });
    return this.get(admin, id);
  }

  /**
   * Engineers eligible for the company's cases with their live workload,
   * least loaded first. The first active one is the recommendation.
   */
  async eligibleEngineers(user: AuthUser, id: string) {
    await this.get(user, id);
    const rows = await this.prisma.financeCompanyEngineer.findMany({
      where: { financeCompanyId: id, user: { organizationId: user.organizationId, role: { code: 'ENGINEER' } } },
      include: { user: { select: { id: true, fullName: true, email: true, isActive: true, engineerProfile: { select: { region: true, employeeCode: true } } } } },
    });
    const ids = rows.map((r) => r.userId);
    const [all, forCompany] = await Promise.all([
      this.prisma.case.groupBy({ by: ['assignedToId'], where: { assignedToId: { in: ids }, status: { in: ACTIVE_WORK } }, _count: { _all: true } }),
      this.prisma.case.groupBy({ by: ['assignedToId'], where: { assignedToId: { in: ids }, status: { in: ACTIVE_WORK }, financeCompanyId: id }, _count: { _all: true } }),
    ]);
    const a = new Map(all.map((g) => [g.assignedToId, g._count._all]));
    const f = new Map(forCompany.map((g) => [g.assignedToId, g._count._all]));
    const list = rows
      .map((r) => ({ ...r.user, activeCases: a.get(r.userId) ?? 0, activeCasesForCompany: f.get(r.userId) ?? 0 }))
      .sort((x, y) => Number(y.isActive) - Number(x.isActive) || x.activeCases - y.activeCases || x.fullName.localeCompare(y.fullName));
    const recommended = list.find((e) => e.isActive) ?? null;
    return { engineers: list.map((e) => ({ ...e, recommended: e.id === recommended?.id })), recommendedId: recommended?.id ?? null };
  }

  // ───────────── Rules used by CasesService ─────────────

  async activeCompany(organizationId: string, id: string) {
    const c = await this.prisma.financeCompany.findFirst({ where: { id, organizationId } });
    if (!c) throw new AppError(HttpStatus.BAD_REQUEST, 'INVALID_FINANCE_COMPANY', 'Finance company not found');
    if (!c.isActive) throw new AppError(HttpStatus.BAD_REQUEST, 'FINANCE_COMPANY_INACTIVE', `${c.name} is inactive`);
    return c;
  }

  /** Backend eligibility rule: a finance-company case may go only to an engineer mapped to that company. */
  /**
   * Explicit administrator action: adds one engineer to a company's eligible list (used by
   * "Link & assign"). Membership only allows assignment; it never grants access to other cases.
   */
  async linkEngineer(admin: AuthUser, financeCompanyId: string, engineerId: string) {
    const exists = await this.prisma.financeCompanyEngineer.findUnique({ where: { financeCompanyId_userId: { financeCompanyId, userId: engineerId } } });
    if (exists) return false;
    await this.prisma.financeCompanyEngineer.create({ data: { financeCompanyId, userId: engineerId } });
    await this.audit.log({ organizationId: admin.organizationId, userId: admin.id, action: 'finance_company.engineer_linked', entity: 'finance_company', entityId: financeCompanyId, metadata: { engineerId } });
    return true;
  }

  async assertEligible(financeCompanyId: string | null, engineerId: string) {
    if (!financeCompanyId) return;
    const ok = await this.prisma.financeCompanyEngineer.findUnique({ where: { financeCompanyId_userId: { financeCompanyId, userId: engineerId } } });
    if (!ok) throw new AppError(HttpStatus.UNPROCESSABLE_ENTITY, 'ENGINEER_NOT_ELIGIBLE', 'This engineer is not eligible for cases from this finance company');
  }

  /**
   * Issues the next ticket inside the caller's transaction. The counter is bumped with a
   * single UPDATE … RETURNING, so concurrent creators get distinct numbers (row lock), and a
   * rolled-back transaction gives its number back. Never uses MAX()+1.
   */
  async issueTicket(tx: Prisma.TransactionClient, organizationId: string, financeCompanyId: string, applicantName: string | null | undefined) {
    const rows = await tx.$queryRaw<{ last_ticket_no: number; ticket_prefix: string; ticket_format: TicketFormat }[]>`
      UPDATE finance_companies SET last_ticket_no = last_ticket_no + 1, updated_at = now()
      WHERE id = ${financeCompanyId}::uuid AND organization_id = ${organizationId}::uuid AND is_active = true
      RETURNING last_ticket_no, ticket_prefix, ticket_format`;
    if (rows.length !== 1) throw new AppError(HttpStatus.BAD_REQUEST, 'FINANCE_COMPANY_INACTIVE', 'Finance company not found or inactive');
    const { last_ticket_no: seq, ticket_prefix: prefix, ticket_format: format } = rows[0];
    return { seq, ticketId: formatTicket(prefix, format, seq, applicantName) };
  }

  // ───────────── Photo requirements ─────────────

  listRequirements(admin: AuthUser) {
    return this.prisma.photoRequirement.findMany({
      where: { organizationId: admin.organizationId },
      orderBy: [{ isActive: 'desc' }, { createdAt: 'asc' }],
      include: { financeCompany: { select: { id: true, name: true, ticketPrefix: true } } },
    });
  }

  async createRequirement(admin: AuthUser, dto: PhotoRequirementDto) {
    if (!photoCategory(dto.categoryId)) throw new AppError(HttpStatus.BAD_REQUEST, 'INVALID_CATEGORY', 'Unknown photo category');
    if (dto.financeCompanyId) await this.get(admin, dto.financeCompanyId);
    // effectiveFrom = now: cases created before this rule existed are never held to it.
    const row = await this.prisma.photoRequirement.create({ data: { ...dto, organizationId: admin.organizationId, effectiveFrom: new Date() } });
    await this.audit.log({ organizationId: admin.organizationId, userId: admin.id, action: 'photo_requirement.create', entity: 'photo_requirement', entityId: row.id, metadata: { categoryId: row.categoryId, minCount: row.minCount } });
    return row;
  }

  async updateRequirement(admin: AuthUser, id: string, dto: UpdatePhotoRequirementDto) {
    const r = await this.prisma.photoRequirement.findFirst({ where: { id, organizationId: admin.organizationId } });
    if (!r) throw new NotFoundException('Photo requirement not found');
    const row = await this.prisma.photoRequirement.update({ where: { id }, data: dto });
    await this.audit.log({ organizationId: admin.organizationId, userId: admin.id, action: 'photo_requirement.update', entity: 'photo_requirement', entityId: id, metadata: { ...dto } });
    return row;
  }

  // ───────────── Helpers ─────────────

  private async takenPrefixes(organizationId: string, excludeId?: string) {
    const rows = await this.prisma.financeCompany.findMany({ where: { organizationId, ...(excludeId ? { id: { not: excludeId } } : {}) }, select: { ticketPrefix: true } });
    return new Set(rows.map((r) => r.ticketPrefix));
  }

  private async assertPrefixFree(organizationId: string, name: string, prefix: string, excludeId?: string) {
    const taken = await this.takenPrefixes(organizationId, excludeId);
    if (taken.has(prefix)) {
      const s = suggestPrefix(name, taken);
      throw new AppError(HttpStatus.CONFLICT, 'PREFIX_TAKEN', `Prefix ${prefix} is already used by another finance company`, { suggested: s.suggested, alternative: s.alternative });
    }
  }
}
