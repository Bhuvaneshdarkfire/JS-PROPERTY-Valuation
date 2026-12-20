import { Injectable } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { CaseAccessService } from '../cases/case-access.service';
import { AuditService } from '../audit/audit.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { versionConflict } from '../common/utils/versioning';
import { UpsertValuationDto } from './valuation.dto';

@Injectable()
export class ValuationsService {
  constructor(private readonly prisma: PrismaService, private readonly access: CaseAccessService, private readonly audit: AuditService) {}

  async get(user: AuthUser, caseId: string) {
    await this.access.forRead(user, caseId);
    return this.prisma.valuationDetail.findUnique({ where: { caseId } });
  }

  async upsert(user: AuthUser, caseId: string, dto: UpsertValuationDto) {
    const c = await this.access.forEngineerWrite(user, caseId);
    const { baseVersion, extra, ...fields } = dto;
    const data = { ...fields, ...(extra ? { extra: extra as object } : {}) };
    const existing = await this.prisma.valuationDetail.findUnique({ where: { caseId } });
    if (!existing) {
      if (baseVersion !== 0) throw versionConflict(null);
      const created = await this.prisma.valuationDetail.create({ data: { caseId, organizationId: c.organizationId, ...data } });
      await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'valuation.create', entity: 'valuation', entityId: created.id });
      return created;
    }
    const res = await this.prisma.valuationDetail.updateMany({ where: { id: existing.id, version: baseVersion }, data: { ...data, version: { increment: 1 } } });
    if (res.count !== 1) throw versionConflict(existing);
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'valuation.update', entity: 'valuation', entityId: existing.id });
    return this.prisma.valuationDetail.findUniqueOrThrow({ where: { id: existing.id } });
  }
}
