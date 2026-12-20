import { BadRequestException, HttpStatus, Inject, Injectable, NotFoundException } from '@nestjs/common';
import { randomUUID } from 'crypto';
import { PrismaService } from '../prisma/prisma.service';
import { CaseAccessService } from '../cases/case-access.service';
import { AuditService } from '../audit/audit.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { AppError } from '../common/utils/errors';
import { sha256 } from '../common/utils/crypto.util';
import { STORAGE_PROVIDER, StorageProvider } from '../storage/storage.provider';
import { checkUpload, safeOriginalName } from './file-validation';
import { BulkUpdateAttachmentsDto, UpdateAttachmentDto, UploadAttachmentDto } from './attachment.dto';
import { FLOOR_PATTERN, isValidPhotoTag, photoCategory } from '../catalog/catalog';
import { AttachmentCategory } from '../generated/prisma/enums';
import { LocationsService } from '../locations/locations.service';
import { canonical } from '../locations/geo';

const PHOTO_LEGACY: AttachmentCategory[] = ['EXTERIOR_PHOTO', 'INTERIOR_PHOTO', 'SITE_PHOTO'];

interface TagInput { photoCategory?: string | null; photoSubcategory?: string | null; floor?: string | null; room?: string | null }

/** Validates a (partial) photo tag against the shared catalogue; returns the legacy category it implies. */
export function checkPhotoTag(t: TagInput, current?: { photoCategory: string | null; photoSubcategory: string | null }): AttachmentCategory | undefined {
  const cat = t.photoCategory !== undefined ? t.photoCategory : current?.photoCategory ?? null;
  let sub = t.photoSubcategory !== undefined ? t.photoSubcategory : current?.photoSubcategory ?? null;
  // Changing the category without naming a subcategory clears a subcategory that no longer fits.
  if (t.photoCategory !== undefined && t.photoSubcategory === undefined && cat && sub && !isValidPhotoTag(cat, sub)) sub = null;
  if (cat == null && sub != null) throw new BadRequestException('photoSubcategory needs a photoCategory');
  if (cat != null && !isValidPhotoTag(cat, sub)) throw new AppError(HttpStatus.BAD_REQUEST, 'INVALID_PHOTO_TAG', sub ? `Subcategory ${sub} does not belong to ${cat}` : `Unknown photo category ${cat}`);
  if (t.floor != null && !FLOOR_PATTERN.test(t.floor)) throw new AppError(HttpStatus.BAD_REQUEST, 'INVALID_FLOOR', `Unknown floor ${t.floor}`);
  return cat ? photoCategory(cat)!.legacy : undefined;
}

const publicFields = { storageKey: true } as const;

@Injectable()
export class AttachmentsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly access: CaseAccessService,
    private readonly audit: AuditService,
    private readonly locations: LocationsService,
    @Inject(STORAGE_PROVIDER) private readonly storage: StorageProvider,
  ) {}

  async list(user: AuthUser, caseId: string) {
    await this.access.forRead(user, caseId);
    return this.prisma.attachment.findMany({ where: { caseId, deletedAt: null }, orderBy: [{ sortOrder: 'asc' }, { createdAt: 'asc' }], omit: publicFields });
  }

  async upload(user: AuthUser, caseId: string, file: Express.Multer.File | undefined, dto: UploadAttachmentDto) {
    if (!file) throw new BadRequestException('file is required');
    if (dto.clientId) {
      const dup = await this.prisma.attachment.findUnique({ where: { clientId: dto.clientId }, omit: publicFields });
      if (dup) {
        await this.access.forRead(user, dup.caseId);
        if (dup.caseId !== caseId) throw new BadRequestException('clientId already used for another case');
        return dup;
      }
    }
    const c = await this.access.forEngineerWrite(user, caseId);
    const implied = checkPhotoTag(dto);
    if (dto.photoCategory && dto.category && !PHOTO_LEGACY.includes(dto.category))
      throw new BadRequestException('photoCategory can only be set on photographs');
    const category = dto.photoCategory ? (dto.category && PHOTO_LEGACY.includes(dto.category) ? dto.category : implied!) : dto.category;
    if (!category) throw new BadRequestException('category or photoCategory is required');
    const check = await checkUpload(file.buffer, category);
    if (!check.ok) throw new AppError(HttpStatus.UNPROCESSABLE_ENTITY, 'INVALID_FILE', check.reason);

    if (dto.drawingId && !(await this.prisma.propertyDrawing.findFirst({ where: { id: dto.drawingId, caseId } })))
      throw new BadRequestException('drawingId does not belong to this case');

    // Server-generated random key: no user input reaches the filesystem path.
    const key = `org/${c.organizationId}/cases/${caseId}/${randomUUID()}.${check.ext}`;
    await this.storage.upload(key, file.buffer, check.mime);
    const assigned = dto.latitude != null ? await this.locations.assignedPoint(caseId) : null;
    try {
      const row = await this.prisma.$transaction(async (tx) => {
      const created = await tx.attachment.create({
        data: {
          organizationId: c.organizationId,
          caseId,
          uploadedById: user.id,
          clientId: dto.clientId,
          category,
          caption: dto.caption,
          photoCategory: dto.photoCategory ?? undefined,
          photoSubcategory: dto.photoSubcategory ?? undefined,
          floor: dto.floor ?? undefined,
          room: dto.room?.trim() || undefined,
          gpsAccuracy: dto.gpsAccuracy,
          captureSource: dto.captureSource,
          originalSizeBytes: dto.originalSizeBytes,
          compression: dto.compression,
          sortOrder: dto.sortOrder ?? 0,
          storageKey: key,
          originalName: safeOriginalName(file.originalname),
          mimeType: check.mime,
          sizeBytes: file.size,
          checksum: sha256(file.buffer),
          capturedAt: dto.capturedAt ? new Date(dto.capturedAt) : undefined,
          // Same canonical values as the location record below: one source of truth for this photo.
          latitude: dto.latitude != null ? canonical(dto.latitude) : undefined,
          longitude: dto.longitude != null ? canonical(dto.longitude) : undefined,
        },
        omit: publicFields,
      });
      const loc = this.locations.photoRecord(dto, { organizationId: c.organizationId, caseId, attachmentId: created.id, userId: user.id, assigned });
      if (loc) await tx.locationRecord.create({ data: loc });
      return created;
      });
      if (dto.drawingId) await this.prisma.propertyDrawing.update({ where: { id: dto.drawingId }, data: { previewFileId: row.id } });
      await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'attachment.upload', entity: 'attachment', entityId: row.id, metadata: { category: row.category, size: row.sizeBytes } });
      return row;
    } catch (err) {
      await this.storage.delete(key); // do not leave orphaned files
      throw err;
    }
  }

  async update(user: AuthUser, id: string, dto: UpdateAttachmentDto) {
    const a = await this.findVisible(user, id);
    await this.access.forEngineerWrite(user, a.caseId);
    const isPhoto = PHOTO_LEGACY.includes(dto.category ?? a.category);
    if ((dto.photoCategory || dto.photoSubcategory || dto.floor || dto.room) && !isPhoto) throw new BadRequestException('Only photographs can be classified');
    if (dto.category && PHOTO_LEGACY.includes(a.category) !== PHOTO_LEGACY.includes(dto.category))
      throw new BadRequestException('A photograph cannot be turned into a document (or back); upload it again instead');
    const implied = checkPhotoTag(dto, a);
    return this.prisma.attachment.update({
      where: { id },
      data: { ...this.tagData(dto, a), caption: dto.caption, sortOrder: dto.sortOrder, category: dto.category ?? (dto.photoCategory !== undefined && implied ? implied : undefined) },
      omit: publicFields,
    });
  }

  /** Move several photos to another category / subcategory / floor / room in one go. */
  async bulkUpdate(user: AuthUser, caseId: string, dto: BulkUpdateAttachmentsDto) {
    const c = await this.access.forEngineerWrite(user, caseId);
    const rows = await this.prisma.attachment.findMany({ where: { id: { in: dto.ids }, caseId, deletedAt: null } });
    if (rows.length !== new Set(dto.ids).size) throw new NotFoundException('One or more photos were not found in this case');
    if (rows.some((r) => !PHOTO_LEGACY.includes(r.category))) throw new BadRequestException('Only photographs can be classified');
    const updated = await this.prisma.$transaction(
      rows.map((r) => {
        const implied = checkPhotoTag(dto, r);
        return this.prisma.attachment.update({ where: { id: r.id }, data: { ...this.tagData(dto, r), category: dto.photoCategory !== undefined && implied ? implied : undefined }, omit: publicFields });
      }),
    );
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'attachment.bulk_update', entity: 'case', entityId: caseId, metadata: { count: rows.length, photoCategory: dto.photoCategory } });
    return updated;
  }

  async bulkRemove(user: AuthUser, caseId: string, ids: string[]) {
    const c = await this.access.forEngineerWrite(user, caseId);
    const rows = await this.prisma.attachment.findMany({ where: { id: { in: ids }, caseId, deletedAt: null } });
    if (rows.length !== new Set(ids).size) throw new NotFoundException('One or more attachments were not found in this case');
    await this.prisma.$transaction([
      this.prisma.attachment.updateMany({ where: { id: { in: ids } }, data: { deletedAt: new Date() } }),
      this.prisma.propertyDrawing.updateMany({ where: { previewFileId: { in: ids } }, data: { previewFileId: null } }),
    ]);
    for (const r of rows) await this.deleteFiles(r.storageKey);
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'attachment.bulk_delete', entity: 'case', entityId: caseId, metadata: { count: rows.length } });
    return { deleted: rows.length };
  }

  /** Persist a manual order: ids[0] gets sortOrder 0, and so on. */
  async reorder(user: AuthUser, caseId: string, ids: string[]) {
    await this.access.forEngineerWrite(user, caseId);
    const n = await this.prisma.attachment.count({ where: { id: { in: ids }, caseId, deletedAt: null } });
    if (n !== new Set(ids).size) throw new NotFoundException('One or more attachments were not found in this case');
    await this.prisma.$transaction(ids.map((id, i) => this.prisma.attachment.update({ where: { id }, data: { sortOrder: i } })));
    return { updated: ids.length };
  }

  private tagData(t: TagInput, current: { photoCategory: string | null; photoSubcategory: string | null }) {
    const clearSub = t.photoCategory !== undefined && t.photoSubcategory === undefined && current.photoSubcategory != null && !isValidPhotoTag(t.photoCategory ?? '', current.photoSubcategory);
    return {
      photoCategory: t.photoCategory,
      photoSubcategory: clearSub || t.photoCategory === null ? null : t.photoSubcategory,
      floor: t.floor,
      room: t.room === undefined ? undefined : t.room?.trim() || null,
    };
  }

  async remove(user: AuthUser, id: string) {
    const a = await this.findVisible(user, id);
    const c = await this.access.forEngineerWrite(user, a.caseId);
    await this.prisma.attachment.update({ where: { id }, data: { deletedAt: new Date() } });
    await this.prisma.propertyDrawing.updateMany({ where: { previewFileId: id }, data: { previewFileId: null } });
    await this.deleteFiles(a.storageKey);
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'attachment.delete', entity: 'attachment', entityId: id });
  }

  /** Removes the original and its cached thumbnail. */
  private async deleteFiles(key: string) {
    await this.storage.delete(key);
    await this.storage.delete(`${key.replace(/\.[a-z0-9]+$/i, '')}.thumb400.jpg`).catch(() => undefined);
  }

  /** Authorized file stream; callers set safe response headers. */
  async open(user: AuthUser, id: string) {
    const a = await this.findVisible(user, id);
    return { meta: a, stream: await this.storage.read(a.storageKey) };
  }

  private async findVisible(user: AuthUser, id: string) {
    const a = await this.prisma.attachment.findFirst({ where: { id, organizationId: user.organizationId, deletedAt: null } });
    if (!a) throw new NotFoundException('Attachment not found');
    await this.access.forRead(user, a.caseId);
    return a;
  }
}
