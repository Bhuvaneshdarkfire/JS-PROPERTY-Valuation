import { BadRequestException, HttpStatus, Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { CaseAccessService } from '../cases/case-access.service';
import { AuditService } from '../audit/audit.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { AppError } from '../common/utils/errors';
import { versionConflict } from '../common/utils/versioning';
import { computeAreas, validateDrawing } from './drawing-geometry';
import { CreateDrawingDto, UpdateDrawingDto } from './drawing.dto';

const MAX_DRAWING_BYTES = 2_000_000;

@Injectable()
export class DrawingsService {
  constructor(private readonly prisma: PrismaService, private readonly access: CaseAccessService, private readonly audit: AuditService) {}

  async list(user: AuthUser, caseId: string) {
    await this.access.forRead(user, caseId);
    return this.prisma.propertyDrawing.findMany({ where: { caseId }, orderBy: { createdAt: 'asc' } });
  }

  async get(user: AuthUser, caseId: string, id: string) {
    await this.access.forRead(user, caseId);
    const d = await this.prisma.propertyDrawing.findFirst({ where: { id, caseId } });
    if (!d) throw new NotFoundException('Drawing not found');
    return { ...d, areas: computeAreas(d.data as any) };
  }

  async create(user: AuthUser, caseId: string, dto: CreateDrawingDto) {
    if (dto.clientId) {
      const dup = await this.prisma.propertyDrawing.findUnique({ where: { clientId: dto.clientId } });
      if (dup) {
        await this.access.forRead(user, dup.caseId);
        if (dup.caseId !== caseId) throw new BadRequestException('clientId already used for another case');
        return dup;
      }
    }
    const c = await this.access.forEngineerWrite(user, caseId);
    const { doc, areas } = this.check(dto.data);
    const row = await this.prisma.propertyDrawing.create({
      data: { caseId, organizationId: c.organizationId, clientId: dto.clientId, name: dto.name, data: doc as object, lengthUnit: doc.unit, areaUnit: areas.unit, totalArea: areas.totalBoundaryArea },
    });
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'drawing.create', entity: 'drawing', entityId: row.id });
    return row;
  }

  async update(user: AuthUser, caseId: string, id: string, dto: UpdateDrawingDto) {
    const c = await this.access.forEngineerWrite(user, caseId);
    const existing = await this.prisma.propertyDrawing.findFirst({ where: { id, caseId } });
    if (!existing) throw new NotFoundException('Drawing not found');
    const extra = dto.data ? this.check(dto.data) : null;
    if (extra && extra.doc.schemaVersion < ((existing.data as { schemaVersion?: number })?.schemaVersion ?? 1))
      throw new AppError(HttpStatus.CONFLICT, 'DRAWING_SCHEMA_NEWER', 'This drawing was saved by a newer app version. Update the app before editing it, so symbols and textures are not lost.');
    const res = await this.prisma.propertyDrawing.updateMany({
      where: { id, version: dto.baseVersion },
      data: {
        name: dto.name,
        ...(extra ? { data: extra.doc as object, lengthUnit: extra.doc.unit, areaUnit: extra.areas.unit, totalArea: extra.areas.totalBoundaryArea } : {}),
        version: { increment: 1 },
      },
    });
    if (res.count !== 1) throw versionConflict(existing);
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'drawing.update', entity: 'drawing', entityId: id });
    return this.prisma.propertyDrawing.findUniqueOrThrow({ where: { id } });
  }

  async remove(user: AuthUser, caseId: string, id: string) {
    const c = await this.access.forEngineerWrite(user, caseId);
    const res = await this.prisma.propertyDrawing.deleteMany({ where: { id, caseId } });
    if (!res.count) throw new NotFoundException('Drawing not found');
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'drawing.delete', entity: 'drawing', entityId: id });
  }

  private check(data: unknown) {
    if (Buffer.byteLength(JSON.stringify(data)) > MAX_DRAWING_BYTES) throw new AppError(HttpStatus.PAYLOAD_TOO_LARGE, 'DRAWING_TOO_LARGE', 'Drawing exceeds 2 MB');
    const v = validateDrawing(data);
    if (!v.ok) throw new AppError(HttpStatus.BAD_REQUEST, 'INVALID_DRAWING', 'Drawing data is invalid', v.errors);
    return { doc: v.doc, areas: computeAreas(v.doc) };
  }
}
