import { HttpStatus, Injectable } from '@nestjs/common';
import { AppError } from '../common/utils/errors';
import { PrismaService } from '../prisma/prisma.service';
import { CaseAccessService } from '../cases/case-access.service';
import { AuditService } from '../audit/audit.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { versionConflict } from '../common/utils/versioning';
import { UpsertInspectionDto } from './inspection.dto';

@Injectable()
export class InspectionsService {
  constructor(private readonly prisma: PrismaService, private readonly access: CaseAccessService, private readonly audit: AuditService) {}

  async get(user: AuthUser, caseId: string) {
    await this.access.forRead(user, caseId);
    return this.prisma.inspection.findUnique({ where: { caseId } });
  }

  async upsert(user: AuthUser, caseId: string, dto: UpsertInspectionDto) {
    const c = await this.access.forEngineerWrite(user, caseId);
    const { baseVersion, clientUpdatedAt, inspectedAt, floorDetails, extra, ...fields } = dto;
    const data = {
      ...fields,
      inspectedAt: inspectedAt ? new Date(inspectedAt) : undefined,
      ...(floorDetails ? { floorDetails: floorDetails as object[] } : {}),
      ...(extra ? { extra: extra as object } : {}),
      clientUpdatedAt: clientUpdatedAt ? new Date(clientUpdatedAt) : undefined,
    };
    const existing = await this.prisma.inspection.findUnique({ where: { caseId } });
    if (dto.constructionStage && dto.constructionStage !== existing?.constructionStage) {
      // A newly chosen stage must come from the case type's list; a value saved before an admin edited the list is kept.
      const t = await this.prisma.case.findUnique({ where: { id: caseId }, select: { caseType: { select: { name: true, stages: true } } } });
      if (!t?.caseType?.stages.includes(dto.constructionStage))
        throw new AppError(HttpStatus.BAD_REQUEST, 'INVALID_STAGE', t?.caseType?.stages.length ? `Choose a stage defined for ${t.caseType.name}` : 'This case type does not track construction stages');
    }
    if (!existing) {
      if (baseVersion !== 0) throw versionConflict(null);
      const created = await this.prisma.inspection.create({ data: { caseId, organizationId: c.organizationId, engineerId: user.id, ...data } });
      await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'inspection.create', entity: 'inspection', entityId: created.id });
      return created;
    }
    const res = await this.prisma.inspection.updateMany({ where: { id: existing.id, version: baseVersion }, data: { ...data, version: { increment: 1 } } });
    if (res.count !== 1) throw versionConflict(existing);
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'inspection.update', entity: 'inspection', entityId: existing.id });
    return this.prisma.inspection.findUniqueOrThrow({ where: { id: existing.id } });
  }
}
