import { Injectable } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { CaseAccessService } from '../cases/case-access.service';
import { AuditService } from '../audit/audit.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { versionConflict } from '../common/utils/versioning';
import { UpsertPropertyDto } from './property.dto';

@Injectable()
export class PropertyService {
  constructor(private readonly prisma: PrismaService, private readonly access: CaseAccessService, private readonly audit: AuditService) {}

  async get(user: AuthUser, caseId: string) {
    await this.access.forRead(user, caseId);
    return this.prisma.property.findUnique({ where: { caseId } });
  }

  async upsert(user: AuthUser, caseId: string, dto: UpsertPropertyDto) {
    const c = await this.access.forEngineerWrite(user, caseId);
    const { baseVersion, clientUpdatedAt, documentRefs, extra, ...fields } = dto;
    const data = {
      ...fields,
      ...(documentRefs ? { documentRefs: documentRefs as object[] } : {}),
      ...(extra ? { extra: extra as object } : {}),
      clientUpdatedAt: clientUpdatedAt ? new Date(clientUpdatedAt) : undefined,
    };
    const existing = await this.prisma.property.findUnique({ where: { caseId } });
    if (!existing) {
      if (baseVersion !== 0) throw versionConflict(null);
      const created = await this.prisma.property.create({ data: { caseId, organizationId: c.organizationId, ...data } });
      await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'property.create', entity: 'property', entityId: created.id });
      return created;
    }
    const res = await this.prisma.property.updateMany({ where: { id: existing.id, version: baseVersion }, data: { ...data, version: { increment: 1 } } });
    if (res.count !== 1) throw versionConflict(existing);
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'property.update', entity: 'property', entityId: existing.id });
    return this.prisma.property.findUniqueOrThrow({ where: { id: existing.id } });
  }
}
