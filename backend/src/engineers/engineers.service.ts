import { Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { AuditService } from '../audit/audit.service';
import { AuthService } from '../auth/auth.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { paginate } from '../common/dto/pagination.dto';
import { Prisma } from '../generated/prisma/client';
import { CaseStatus } from '../generated/prisma/enums';
import { CreateEngineerDto, EngineerQueryDto, UpdateEngineerDto } from './dto/engineer.dto';

const ACTIVE_STATUSES: CaseStatus[] = ['ASSIGNED', 'IN_PROGRESS', 'CORRECTION_REQUIRED'];
const select = {
  id: true, email: true, fullName: true, phone: true, isActive: true, lastLoginAt: true, createdAt: true,
  engineerProfile: true,
} satisfies Prisma.UserSelect;

@Injectable()
export class EngineersService {
  constructor(private readonly prisma: PrismaService, private readonly audit: AuditService) {}

  async list(admin: AuthUser, q: EngineerQueryDto) {
    const where: Prisma.UserWhereInput = { organizationId: admin.organizationId, role: { code: 'ENGINEER' } };
    if (q.isActive !== undefined) where.isActive = q.isActive;
    if (q.region) where.engineerProfile = { is: { region: { contains: q.region, mode: 'insensitive' } } };
    if (q.search) {
      const s = { contains: q.search, mode: 'insensitive' as const };
      where.OR = [{ fullName: s }, { email: s }, { phone: s }, { engineerProfile: { is: { employeeCode: s } } }];
    }
    const [rows, total] = await Promise.all([
      this.prisma.user.findMany({ where, select, orderBy: { fullName: q.order === 'desc' ? 'desc' : 'asc' }, skip: (q.page - 1) * q.limit, take: q.limit }),
      this.prisma.user.count({ where }),
    ]);
    const workload = await this.workload(rows.map((r) => r.id));
    return paginate(rows.map((r) => ({ ...r, workload: workload[r.id] ?? emptyWorkload() })), total, q);
  }

  async get(admin: AuthUser, id: string) {
    const u = await this.prisma.user.findFirst({ where: { id, organizationId: admin.organizationId, role: { code: 'ENGINEER' } }, select });
    if (!u) throw new NotFoundException('Engineer not found');
    const workload = await this.workload([id]);
    const recentCases = await this.prisma.case.findMany({
      where: { assignedToId: id },
      orderBy: { updatedAt: 'desc' },
      take: 10,
      select: { id: true, referenceNo: true, title: true, status: true, assignedAt: true, dueDate: true },
    });
    return { ...u, workload: workload[id] ?? emptyWorkload(), recentCases };
  }

  async create(admin: AuthUser, dto: CreateEngineerDto) {
    const role = await this.prisma.role.findUniqueOrThrow({ where: { code: 'ENGINEER' } });
    const { email, fullName, phone, password, joinedOn, ...profile } = dto;
    const user = await this.prisma.user.create({
      data: {
        organizationId: admin.organizationId,
        roleId: role.id,
        email,
        fullName,
        phone,
        passwordHash: await AuthService.hashPassword(password),
        engineerProfile: { create: { organizationId: admin.organizationId, ...profile, joinedOn: joinedOn ? new Date(joinedOn) : undefined } },
      },
      select,
    });
    await this.audit.log({ organizationId: admin.organizationId, userId: admin.id, action: 'engineer.create', entity: 'user', entityId: user.id });
    return user;
  }

  async update(admin: AuthUser, id: string, dto: UpdateEngineerDto) {
    await this.get(admin, id);
    const { fullName, phone, isActive, joinedOn, ...profile } = dto;
    const updated = await this.prisma.user.update({
      where: { id },
      data: {
        fullName,
        phone,
        isActive,
        engineerProfile: { update: { ...profile, joinedOn: joinedOn ? new Date(joinedOn) : undefined } },
      },
      select,
    });
    // Deactivation ends all sessions immediately.
    if (isActive === false) await this.prisma.refreshToken.updateMany({ where: { userId: id, revokedAt: null }, data: { revokedAt: new Date() } });
    await this.audit.log({ organizationId: admin.organizationId, userId: admin.id, action: 'engineer.update', entity: 'user', entityId: id, metadata: { fields: Object.keys(dto) } });
    return updated;
  }

  async setPassword(admin: AuthUser, id: string, password: string) {
    await this.get(admin, id);
    await this.prisma.$transaction([
      this.prisma.user.update({ where: { id }, data: { passwordHash: await AuthService.hashPassword(password), passwordChangedAt: new Date(), failedLoginCount: 0, lockedUntil: null } }),
      this.prisma.refreshToken.updateMany({ where: { userId: id, revokedAt: null }, data: { revokedAt: new Date() } }),
    ]);
    await this.audit.log({ organizationId: admin.organizationId, userId: admin.id, action: 'engineer.password_set', entity: 'user', entityId: id });
  }

  private async workload(ids: string[]) {
    if (!ids.length) return {};
    const groups = await this.prisma.case.groupBy({ by: ['assignedToId', 'status'], where: { assignedToId: { in: ids } }, _count: { _all: true } });
    const out: Record<string, ReturnType<typeof emptyWorkload>> = {};
    for (const g of groups) {
      const w = (out[g.assignedToId!] ??= emptyWorkload());
      w.total += g._count._all;
      if (ACTIVE_STATUSES.includes(g.status)) w.active += g._count._all;
      if (g.status === 'SUBMITTED' || g.status === 'UNDER_REVIEW' || g.status === 'RESUBMITTED') w.inReview += g._count._all;
      if (g.status === 'APPROVED') w.approved += g._count._all;
    }
    return out;
  }
}

function emptyWorkload() {
  return { total: 0, active: 0, inReview: 0, approved: 0 };
}
