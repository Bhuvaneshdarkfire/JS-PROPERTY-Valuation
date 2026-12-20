import { HttpStatus, Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { AuditService } from '../audit/audit.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { AppError } from '../common/utils/errors';
import { Prisma, PrismaClient } from '../generated/prisma/client';
import { CreateCaseTypeDto, UpdateCaseTypeDto } from './case-types.dto';

/** Fields of a case type that clients (web and app) receive with a case. */
export const CASE_TYPE_BRIEF = { select: { id: true, name: true, code: true, color: true, stages: true, requireStage: true } } as const;

export const DEFAULT_CASE_TYPES = [
  { name: 'Normal Case', code: 'NORMAL', description: 'Standard property valuation of a completed property.', color: '#2563EB', sortOrder: 1, isDefault: true, stages: [] as string[], requireStage: false },
  {
    name: 'Stage Case', code: 'STAGE', description: 'Valuation of a property under construction; the engineer records the construction stage reached.', color: '#D97706', sortOrder: 2, isDefault: false,
    stages: ['Site clearance / excavation', 'Foundation', 'Plinth level', 'Lintel level', 'Roof slab', 'Brickwork & plastering', 'Flooring & finishing', 'Completed'], requireStage: true,
  },
];

/** Creates the two starting types for an organization that has none (idempotent). */
export async function ensureDefaultCaseTypes(prisma: Pick<PrismaClient, 'caseType'>, organizationId: string) {
  if ((await prisma.caseType.count({ where: { organizationId } })) > 0) return;
  await prisma.caseType.createMany({ data: DEFAULT_CASE_TYPES.map((t) => ({ ...t, organizationId })), skipDuplicates: true });
}

export const codeFromName = (name: string) => {
  const c = name.normalize('NFKD').toUpperCase().replace(/[^A-Z0-9]+/g, '_').replace(/^_+|_+$/g, '').replace(/^(\d)/, 'T_$1');
  return (c.length >= 2 ? c : `TYPE_${c}`).slice(0, 30);
};

@Injectable()
export class CaseTypesService {
  constructor(private readonly prisma: PrismaService, private readonly audit: AuditService) {}

  async list(user: AuthUser, activeOnly = false) {
    const rows = await this.prisma.caseType.findMany({
      where: { organizationId: user.organizationId, ...(activeOnly ? { isActive: true } : {}) },
      orderBy: [{ sortOrder: 'asc' }, { name: 'asc' }],
      include: { _count: { select: { cases: true } } },
    });
    const open = await this.prisma.case.groupBy({ by: ['caseTypeId'], where: { caseTypeId: { in: rows.map((r) => r.id) }, status: { notIn: ['APPROVED', 'REJECTED', 'CANCELLED'] } }, _count: { _all: true } });
    const openBy = new Map(open.map((o) => [o.caseTypeId, o._count._all]));
    return rows.map(({ _count, ...r }) => ({ ...r, caseCount: _count.cases, openCases: openBy.get(r.id) ?? 0 }));
  }

  async get(user: AuthUser, id: string) {
    const t = await this.prisma.caseType.findFirst({ where: { id, organizationId: user.organizationId } });
    if (!t) throw new NotFoundException('Case type not found');
    return t;
  }

  /** Type to store on a new case: the requested active type, or the organization's default (may be none). */
  async resolveForCase(organizationId: string, caseTypeId?: string | null) {
    if (caseTypeId) {
      const t = await this.prisma.caseType.findFirst({ where: { id: caseTypeId, organizationId } });
      if (!t) throw new AppError(HttpStatus.BAD_REQUEST, 'CASE_TYPE_NOT_FOUND', 'Case type not found');
      if (!t.isActive) throw new AppError(HttpStatus.UNPROCESSABLE_ENTITY, 'CASE_TYPE_INACTIVE', `Case type ${t.name} is inactive`);
      return t.id;
    }
    const d = await this.prisma.caseType.findFirst({ where: { organizationId, isDefault: true, isActive: true } });
    return d?.id ?? null;
  }

  async create(user: AuthUser, dto: CreateCaseTypeDto) {
    const code = dto.code ?? codeFromName(dto.name);
    this.checkStageRule(dto.stages ?? [], dto.requireStage ?? false);
    if (dto.isDefault && dto.isActive === false) throw new AppError(HttpStatus.BAD_REQUEST, 'DEFAULT_INACTIVE', 'The default case type must be active');
    const sortOrder = dto.sortOrder ?? ((await this.prisma.caseType.aggregate({ where: { organizationId: user.organizationId }, _max: { sortOrder: true } }))._max.sortOrder ?? 0) + 1;
    const row = await this.write(() =>
      this.prisma.$transaction(async (tx) => {
        if (dto.isDefault) await tx.caseType.updateMany({ where: { organizationId: user.organizationId, isDefault: true }, data: { isDefault: false } });
        return tx.caseType.create({ data: { ...dto, code, sortOrder, stages: dto.stages ?? [], organizationId: user.organizationId } });
      }),
    );
    await this.audit.log({ organizationId: user.organizationId, userId: user.id, action: 'case_type.create', entity: 'case_type', entityId: row.id, metadata: { name: row.name, code: row.code } });
    return row;
  }

  async update(user: AuthUser, id: string, dto: UpdateCaseTypeDto) {
    const t = await this.get(user, id);
    const isActive = dto.isActive ?? t.isActive;
    const isDefault = dto.isDefault ?? t.isDefault;
    if (isDefault && !isActive) throw new AppError(HttpStatus.CONFLICT, 'DEFAULT_INACTIVE', 'Choose another default case type before deactivating this one');
    if (t.isDefault && dto.isDefault === false) throw new AppError(HttpStatus.CONFLICT, 'DEFAULT_REQUIRED', 'Mark another case type as default instead');
    this.checkStageRule(dto.stages ?? t.stages, dto.requireStage ?? t.requireStage);
    const row = await this.write(() =>
      this.prisma.$transaction(async (tx) => {
        if (dto.isDefault && !t.isDefault) await tx.caseType.updateMany({ where: { organizationId: user.organizationId, isDefault: true }, data: { isDefault: false } });
        return tx.caseType.update({ where: { id }, data: dto });
      }),
    );
    await this.audit.log({ organizationId: user.organizationId, userId: user.id, action: 'case_type.update', entity: 'case_type', entityId: id, metadata: { fields: Object.keys(dto) } });
    return row;
  }

  /** Only unused types can be deleted; types already on cases are deactivated instead. */
  async remove(user: AuthUser, id: string) {
    const t = await this.get(user, id);
    if (t.isDefault) throw new AppError(HttpStatus.CONFLICT, 'DEFAULT_REQUIRED', 'Mark another case type as default before deleting this one');
    const used = await this.prisma.case.count({ where: { caseTypeId: id } });
    if (used > 0) throw new AppError(HttpStatus.CONFLICT, 'CASE_TYPE_IN_USE', `${t.name} is used by ${used} case${used === 1 ? '' : 's'}; deactivate it instead`);
    await this.prisma.caseType.delete({ where: { id } });
    await this.audit.log({ organizationId: user.organizationId, userId: user.id, action: 'case_type.delete', entity: 'case_type', entityId: id, metadata: { name: t.name, code: t.code } });
    return { deleted: true };
  }

  private checkStageRule(stages: string[], requireStage: boolean) {
    if (requireStage && stages.length === 0) throw new AppError(HttpStatus.BAD_REQUEST, 'STAGES_REQUIRED', 'Add at least one construction stage before making the stage required');
  }

  private async write<T>(fn: () => Promise<T>): Promise<T> {
    try {
      return await fn();
    } catch (e) {
      if (e instanceof Prisma.PrismaClientKnownRequestError && e.code === 'P2002') throw new AppError(HttpStatus.CONFLICT, 'CASE_TYPE_EXISTS', 'A case type with this name or code already exists');
      throw e;
    }
  }
}
