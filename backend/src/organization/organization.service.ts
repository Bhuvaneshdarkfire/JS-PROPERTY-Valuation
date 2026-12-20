import { HttpStatus, Inject, Injectable, NotFoundException } from '@nestjs/common';
import { randomUUID } from 'crypto';
import { Prisma } from '../generated/prisma/client';
import { PrismaService } from '../prisma/prisma.service';
import { AuditService } from '../audit/audit.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { AppError } from '../common/utils/errors';
import { paginate } from '../common/dto/pagination.dto';
import { STORAGE_PROVIDER, StorageProvider } from '../storage/storage.provider';
import { checkUpload } from '../attachments/file-validation';
import { AuditQueryDto, UpdateOrganizationDto } from './organization.dto';

const publicOrg = { id: true, name: true, code: true, address: true, phone: true, email: true, website: true, logoKey: true, settings: true, updatedAt: true } as const;

@Injectable()
export class OrganizationService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly audit: AuditService,
    @Inject(STORAGE_PROVIDER) private readonly storage: StorageProvider,
  ) {}

  async get(user: AuthUser) {
    const o = await this.prisma.organization.findUniqueOrThrow({ where: { id: user.organizationId }, select: publicOrg });
    const { logoKey, ...rest } = o;
    return { ...rest, hasLogo: !!logoKey };
  }

  async update(user: AuthUser, dto: UpdateOrganizationDto) {
    const cur = await this.prisma.organization.findUniqueOrThrow({ where: { id: user.organizationId } });
    const settings = dto.settings ? { ...(cur.settings as Record<string, unknown>), ...dto.settings } : undefined;
    await this.prisma.organization.update({ where: { id: cur.id }, data: { ...dto, settings: settings as Prisma.InputJsonValue | undefined } });
    await this.audit.log({ organizationId: cur.id, userId: user.id, action: 'organization.update', entity: 'organization', entityId: cur.id, metadata: { fields: Object.keys(dto) } });
    return this.get(user);
  }

  async setLogo(user: AuthUser, file: Express.Multer.File | undefined) {
    if (!file) throw new AppError(HttpStatus.BAD_REQUEST, 'VALIDATION_ERROR', 'file is required');
    const check = await checkUpload(file.buffer, 'OTHER');
    if (!check.ok || !['image/png', 'image/jpeg'].includes(check.mime)) throw new AppError(HttpStatus.UNPROCESSABLE_ENTITY, 'INVALID_FILE', 'Logo must be a PNG or JPEG image');
    if (file.size > 2 * 1024 * 1024) throw new AppError(HttpStatus.UNPROCESSABLE_ENTITY, 'INVALID_FILE', 'Logo must be 2 MB or smaller');
    const cur = await this.prisma.organization.findUniqueOrThrow({ where: { id: user.organizationId } });
    const key = `org/${cur.id}/branding/${randomUUID()}.${check.ext}`;
    await this.storage.upload(key, file.buffer, check.mime);
    await this.prisma.organization.update({ where: { id: cur.id }, data: { logoKey: key } });
    if (cur.logoKey) await this.storage.delete(cur.logoKey).catch(() => undefined);
    await this.audit.log({ organizationId: cur.id, userId: user.id, action: 'organization.logo', entity: 'organization', entityId: cur.id });
    return this.get(user);
  }

  async logo(user: AuthUser) {
    const o = await this.prisma.organization.findUniqueOrThrow({ where: { id: user.organizationId } });
    if (!o.logoKey) throw new NotFoundException('No logo');
    const meta = await this.storage.getMetadata(o.logoKey);
    if (!meta) throw new NotFoundException('No logo');
    return { mime: o.logoKey.endsWith('.png') ? 'image/png' : 'image/jpeg', size: meta.sizeBytes, stream: await this.storage.read(o.logoKey) };
  }

  async auditLogs(user: AuthUser, q: AuditQueryDto) {
    const where: Prisma.AuditLogWhereInput = {
      organizationId: user.organizationId,
      ...(q.userId ? { userId: q.userId } : {}),
      ...(q.entity ? { entity: q.entity } : {}),
      ...(q.entityId ? { entityId: q.entityId } : {}),
      ...(q.action ? { action: { startsWith: q.action } } : {}),
      ...(q.search ? { OR: [{ action: { contains: q.search, mode: 'insensitive' } }, { user: { fullName: { contains: q.search, mode: 'insensitive' } } }] } : {}),
    };
    const [rows, total] = await this.prisma.$transaction([
      this.prisma.auditLog.findMany({
        where,
        orderBy: { createdAt: q.order },
        skip: (q.page - 1) * q.limit,
        take: q.limit,
        select: { id: true, action: true, entity: true, entityId: true, metadata: true, ipAddress: true, createdAt: true, user: { select: { id: true, fullName: true, email: true } } },
      }),
      this.prisma.auditLog.count({ where }),
    ]);
    return paginate(rows, total, q);
  }
}
