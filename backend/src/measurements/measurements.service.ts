import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { CaseAccessService } from '../cases/case-access.service';
import { AuditService } from '../audit/audit.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { versionConflict } from '../common/utils/versioning';
import { rectArea, areaUnitFor } from '../common/utils/units';
import { CreateMeasurementDto, UpdateMeasurementDto } from './measurement.dto';
import { AreaUnit, LengthUnit } from '../generated/prisma/enums';

@Injectable()
export class MeasurementsService {
  constructor(private readonly prisma: PrismaService, private readonly access: CaseAccessService, private readonly audit: AuditService) {}

  async list(user: AuthUser, caseId: string) {
    await this.access.forRead(user, caseId);
    return this.prisma.measurement.findMany({ where: { caseId }, orderBy: [{ sortOrder: 'asc' }, { createdAt: 'asc' }] });
  }

  /** Idempotent when clientId is supplied: a repeat create returns the existing row. */
  async create(user: AuthUser, caseId: string, dto: CreateMeasurementDto) {
    if (dto.clientId) {
      const dup = await this.prisma.measurement.findUnique({ where: { clientId: dto.clientId } });
      if (dup) {
        await this.access.forRead(user, dup.caseId);
        if (dup.caseId !== caseId) throw new BadRequestException('clientId already used for another case');
        return dup;
      }
    }
    const c = await this.access.forEngineerWrite(user, caseId);
    const lengthUnit = dto.lengthUnit ?? 'FT';
    const areaUnit = dto.areaUnit ?? areaUnitFor(lengthUnit);
    const row = await this.prisma.measurement.create({
      data: { ...dto, lengthUnit, areaUnit, area: dto.area ?? derivedArea(dto.length, dto.width, lengthUnit, areaUnit), caseId, organizationId: c.organizationId },
    });
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'measurement.create', entity: 'measurement', entityId: row.id });
    return row;
  }

  async update(user: AuthUser, caseId: string, id: string, dto: UpdateMeasurementDto) {
    const c = await this.access.forEngineerWrite(user, caseId);
    const existing = await this.prisma.measurement.findFirst({ where: { id, caseId } });
    if (!existing) throw new NotFoundException('Measurement not found');
    const { baseVersion, ...fields } = dto;
    const lengthUnit = fields.lengthUnit ?? existing.lengthUnit;
    const areaUnit = fields.areaUnit ?? existing.areaUnit;
    const length = fields.length ?? num(existing.length);
    const width = fields.width ?? num(existing.width);
    // Recompute derived area only when dimensions changed and no explicit area was sent.
    const dimsChanged = fields.length !== undefined || fields.width !== undefined || fields.lengthUnit !== undefined || fields.areaUnit !== undefined;
    const area = fields.area ?? (dimsChanged ? derivedArea(length, width, lengthUnit, areaUnit) : undefined);
    const res = await this.prisma.measurement.updateMany({
      where: { id, version: baseVersion },
      data: { ...fields, lengthUnit, areaUnit, ...(area !== undefined ? { area } : {}), version: { increment: 1 } },
    });
    if (res.count !== 1) throw versionConflict(existing);
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'measurement.update', entity: 'measurement', entityId: id });
    return this.prisma.measurement.findUniqueOrThrow({ where: { id } });
  }

  async remove(user: AuthUser, caseId: string, id: string) {
    const c = await this.access.forEngineerWrite(user, caseId);
    const res = await this.prisma.measurement.deleteMany({ where: { id, caseId } });
    if (!res.count) throw new NotFoundException('Measurement not found');
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'measurement.delete', entity: 'measurement', entityId: id });
  }
}

const num = (d: { toNumber(): number } | null) => (d == null ? undefined : d.toNumber());

function derivedArea(length: number | undefined, width: number | undefined, lu: LengthUnit, au: AreaUnit) {
  return length != null && width != null ? rectArea(length, width, lu, au) : null;
}
