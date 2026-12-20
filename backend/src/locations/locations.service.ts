import { BadRequestException, HttpStatus, Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { CaseAccessService } from '../cases/case-access.service';
import { AuditService } from '../audit/audit.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { AppError } from '../common/utils/errors';
import { Prisma } from '../generated/prisma/client';
import { LocationType } from '../generated/prisma/enums';
import { Address, addressLine } from './address';
import { canonical, classify, haversineM, thresholds, validLat, validLng } from './geo';
import { CreateLocationDto, DetectedAddressDto, LocationFixFields, ReviewLocationDto, UpdateAddressDto } from './location.dto';

/** Fields of a location record that clients see. */
export const LOCATION_SELECT = {
  id: true, caseId: true, attachmentId: true, clientId: true, type: true, latitude: true, longitude: true, accuracyM: true, altitudeM: true,
  headingDeg: true, locationAt: true, capturedAt: true, receivedAt: true, source: true, isMock: true, detectedAddress: true, confirmedAddress: true,
  addressState: true, geocoder: true, geocodedAt: true, distanceM: true, verification: true, engineerRemarks: true, reviewStatus: true,
  reviewNote: true, reviewedAt: true, correctsId: true, createdAt: true,
  createdBy: { select: { id: true, fullName: true } },
  reviewedBy: { select: { id: true, fullName: true } },
} satisfies Prisma.LocationRecordSelect;

export interface PhotoLocationInput extends LocationFixFields {
  latitude?: number;
  longitude?: number;
  gpsAccuracy?: number;
  capturedAt?: string;
  captureSource?: string;
}

type Point = { lat: number; lng: number } | null;
const num = (d: Prisma.Decimal | null | undefined) => (d == null ? null : Number(d));

@Injectable()
export class LocationsService {
  constructor(private readonly prisma: PrismaService, private readonly access: CaseAccessService, private readonly audit: AuditService) {}

  /** The administrator-provided property point, if any. */
  async assignedPoint(caseId: string, db: Prisma.TransactionClient | PrismaService = this.prisma): Promise<Point> {
    const p = await db.property.findUnique({ where: { caseId }, select: { latitude: true, longitude: true } });
    return p?.latitude != null && p.longitude != null ? { lat: Number(p.latitude), lng: Number(p.longitude) } : null;
  }

  verify(lat: number, lng: number, accuracyM: number | null | undefined, assigned: Point) {
    const distanceM = assigned ? haversineM(assigned.lat, assigned.lng, lat, lng) : null;
    return { distanceM, verification: classify(distanceM, accuracyM ?? null) };
  }

  /**
   * Builds the location record for an uploaded photo from the very values stored on the attachment.
   * Gallery imports may only carry coordinates read from the photo's own EXIF.
   */
  photoRecord(input: PhotoLocationInput, ctx: { organizationId: string; caseId: string; attachmentId: string; userId: string; assigned: Point }): Prisma.LocationRecordCreateManyInput | null {
    if (input.latitude == null || input.longitude == null) return null;
    const source = input.locationSource ?? (input.captureSource === 'GALLERY' ? undefined : 'GPS');
    if (input.captureSource === 'GALLERY' && source !== 'EXIF')
      throw new AppError(HttpStatus.BAD_REQUEST, 'GALLERY_LOCATION_NEEDS_EXIF', 'Imported photos may only carry coordinates read from the photo itself (EXIF)');
    const type: LocationType = source === 'EXIF' ? 'IMPORTED_EXIF' : 'PHOTO_CAPTURE';
    const accuracy = input.accuracyM ?? input.gpsAccuracy;
    const v = this.verify(input.latitude, input.longitude, accuracy, ctx.assigned);
    return {
      organizationId: ctx.organizationId,
      caseId: ctx.caseId,
      attachmentId: ctx.attachmentId,
      createdById: ctx.userId,
      type,
      latitude: canonical(input.latitude),
      longitude: canonical(input.longitude),
      accuracyM: accuracy,
      altitudeM: input.altitudeM,
      headingDeg: input.headingDeg,
      locationAt: input.locationAt ? new Date(input.locationAt) : undefined,
      capturedAt: input.capturedAt ? new Date(input.capturedAt) : undefined,
      source: source ?? 'GPS',
      isMock: input.isMock,
      detectedAddress: (input.detectedAddress ?? undefined) as Prisma.InputJsonValue | undefined,
      addressState: input.detectedAddress ? 'DETECTED' : 'PENDING',
      geocoder: input.detectedAddress ? input.geocoder : undefined,
      geocodedAt: input.detectedAddress && input.geocodedAt ? new Date(input.geocodedAt) : undefined,
      distanceM: v.distanceM ?? undefined,
      verification: v.verification,
      reviewStatus: v.verification === 'MISMATCH' || v.verification === 'REVIEW' ? 'PENDING' : undefined,
    };
  }

  async list(user: AuthUser, caseId: string) {
    await this.access.forRead(user, caseId);
    const [property, records, photosTotal] = await Promise.all([
      this.prisma.property.findUnique({ where: { caseId }, select: { latitude: true, longitude: true, addressLine1: true, addressLine2: true, locality: true, city: true, district: true, state: true, pincode: true } }),
      this.prisma.locationRecord.findMany({
        where: { caseId, OR: [{ attachmentId: null }, { attachment: { deletedAt: null } }] },
        select: { ...LOCATION_SELECT, attachment: { select: { id: true, category: true, photoCategory: true, photoSubcategory: true, caption: true, capturedAt: true, captureSource: true, mimeType: true } } },
        orderBy: { createdAt: 'asc' },
      }),
      this.prisma.attachment.count({ where: { caseId, deletedAt: null, category: { in: ['EXTERIOR_PHOTO', 'INTERIOR_PHOTO', 'SITE_PHOTO'] } } }),
    ]);
    const assigned: Point = property?.latitude != null && property.longitude != null ? { lat: Number(property.latitude), lng: Number(property.longitude) } : null;
    // Distances are re-evaluated against the current assigned point; the stored values are the result at capture time.
    const out = records.map((r) => {
      const live = this.verify(Number(r.latitude), Number(r.longitude), num(r.accuracyM), assigned);
      return { ...r, current: { distanceM: live.distanceM == null ? null : Math.round(live.distanceM * 100) / 100, verification: live.verification } };
    });
    const photoIds = new Set(out.filter((r) => r.attachmentId).map((r) => r.attachmentId));
    const assignedAddress = property ? [property.addressLine1, property.addressLine2, property.locality, property.city, property.district, property.state, property.pincode].filter(Boolean).join(', ') || null : null;
    return {
      assigned: assigned ? { latitude: property!.latitude, longitude: property!.longitude, address: assignedAddress } : null,
      assignedAddress,
      thresholds: thresholds(),
      records: out,
      summary: {
        photos: photosTotal,
        photosWithLocation: photoIds.size,
        photosWithoutLocation: Math.max(0, photosTotal - photoIds.size),
        mismatches: out.filter((r) => r.current.verification === 'MISMATCH').length,
        reviewPending: out.filter((r) => r.reviewStatus === 'PENDING').length,
        confirmed: out.filter((r) => r.type === 'ENGINEER_CONFIRMED').length > 0,
      },
    };
  }

  private async writableCase(user: AuthUser, caseId: string, adminAllowed = false) {
    if (adminAllowed && user.role === 'ADMIN') return this.access.forRead(user, caseId);
    return this.access.forEngineerWrite(user, caseId);
  }

  async create(user: AuthUser, caseId: string, dto: CreateLocationDto) {
    if (dto.clientId) {
      const dup = await this.prisma.locationRecord.findUnique({ where: { clientId: dto.clientId }, select: LOCATION_SELECT });
      if (dup) {
        await this.access.forRead(user, dup.caseId);
        if (dup.caseId !== caseId) throw new BadRequestException('clientId already used for another case');
        return dup; // offline retry: idempotent
      }
    }
    if (!validLat(dto.latitude) || !validLng(dto.longitude)) throw new AppError(HttpStatus.BAD_REQUEST, 'INVALID_COORDINATES', 'Latitude must be -90..90 and longitude -180..180');
    if (user.role === 'ADMIN' && dto.type !== 'MANUAL_CORRECTION') throw new AppError(HttpStatus.FORBIDDEN, 'ENGINEER_ONLY', 'Only the assigned engineer can confirm a location on site');
    const c = await this.writableCase(user, caseId, true);
    let corrects: { id: string; latitude: Prisma.Decimal; longitude: Prisma.Decimal } | null = null;
    if (dto.type === 'MANUAL_CORRECTION') {
      if (!dto.correctsId) throw new BadRequestException('correctsId is required for a manual correction');
      corrects = await this.prisma.locationRecord.findFirst({ where: { id: dto.correctsId, caseId }, select: { id: true, latitude: true, longitude: true } });
      if (!corrects) throw new NotFoundException('Location record to correct not found in this case');
    }
    if (dto.type === 'IMPORTED_OCR') {
      if (!dto.attachmentId || !(await this.prisma.attachment.findFirst({ where: { id: dto.attachmentId, caseId, deletedAt: null } })))
        throw new BadRequestException('attachmentId of a photo in this case is required for OCR coordinates');
    }
    const source = dto.type === 'MANUAL_CORRECTION' ? 'MAP' : dto.type === 'IMPORTED_OCR' ? 'OCR' : (dto.locationSource ?? 'GPS');
    const v = this.verify(dto.latitude, dto.longitude, dto.accuracyM, await this.assignedPoint(caseId));
    const row = await this.prisma.locationRecord.create({
      data: {
        organizationId: c.organizationId,
        caseId,
        clientId: dto.clientId,
        attachmentId: dto.type === 'IMPORTED_OCR' ? dto.attachmentId : undefined,
        type: dto.type,
        latitude: canonical(dto.latitude),
        longitude: canonical(dto.longitude),
        accuracyM: dto.type === 'MANUAL_CORRECTION' ? undefined : dto.accuracyM,
        altitudeM: dto.altitudeM,
        headingDeg: dto.headingDeg,
        locationAt: dto.locationAt ? new Date(dto.locationAt) : undefined,
        capturedAt: dto.capturedAt ? new Date(dto.capturedAt) : new Date(),
        source,
        isMock: dto.isMock,
        detectedAddress: (dto.detectedAddress ?? undefined) as Prisma.InputJsonValue | undefined,
        confirmedAddress: (dto.confirmedAddress ?? undefined) as Prisma.InputJsonValue | undefined,
        addressState: dto.confirmedAddress ? 'CONFIRMED' : dto.detectedAddress ? 'DETECTED' : 'PENDING',
        geocoder: dto.detectedAddress ? dto.geocoder : undefined,
        geocodedAt: dto.detectedAddress && dto.geocodedAt ? new Date(dto.geocodedAt) : undefined,
        distanceM: v.distanceM ?? undefined,
        verification: v.verification,
        engineerRemarks: dto.engineerRemarks,
        reviewStatus: v.verification === 'MISMATCH' || v.verification === 'REVIEW' || dto.type !== 'ENGINEER_CONFIRMED' ? 'PENDING' : undefined,
        correctsId: corrects?.id,
        createdById: user.id,
      },
      select: LOCATION_SELECT,
    });
    await this.audit.log({
      organizationId: c.organizationId, userId: user.id, entity: 'location', entityId: row.id,
      action: dto.type === 'MANUAL_CORRECTION' ? 'location.correct' : dto.type === 'IMPORTED_OCR' ? 'location.ocr' : 'location.confirm',
      metadata: {
        caseId, latitude: row.latitude.toString(), longitude: row.longitude.toString(), accuracyM: dto.accuracyM ?? null,
        ...(corrects ? { correctsId: corrects.id, from: { latitude: corrects.latitude.toString(), longitude: corrects.longitude.toString() } } : {}),
      },
    });
    return row;
  }

  private async record(user: AuthUser, id: string) {
    const r = await this.prisma.locationRecord.findFirst({ where: { id, organizationId: user.organizationId } });
    if (!r) throw new NotFoundException('Location record not found');
    return r;
  }

  /** Engineer confirms or corrects the address text. Coordinates never change. */
  async updateAddress(user: AuthUser, id: string, dto: UpdateAddressDto) {
    const r = await this.record(user, id);
    const c = await this.writableCase(user, r.caseId);
    const row = await this.prisma.locationRecord.update({ where: { id }, data: { confirmedAddress: dto.confirmedAddress as Prisma.InputJsonValue, addressState: dto.addressState }, select: LOCATION_SELECT });
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'location.address', entity: 'location', entityId: id, metadata: { caseId: r.caseId, state: dto.addressState, address: addressLine(dto.confirmedAddress) } });
    return row;
  }

  /** Deferred lookup result (e.g. after the device came back online). Never replaces a confirmed address. */
  async setDetectedAddress(user: AuthUser, id: string, dto: DetectedAddressDto) {
    const r = await this.record(user, id);
    await this.writableCase(user, r.caseId);
    if (r.addressState === 'CONFIRMED' || r.addressState === 'CORRECTED') return this.prisma.locationRecord.findUnique({ where: { id }, select: LOCATION_SELECT });
    return this.prisma.locationRecord.update({
      where: { id },
      data: {
        detectedAddress: dto.addressState === 'DETECTED' && dto.detectedAddress ? (dto.detectedAddress as Prisma.InputJsonValue) : Prisma.DbNull,
        addressState: dto.addressState === 'DETECTED' && dto.detectedAddress ? 'DETECTED' : 'UNAVAILABLE',
        geocoder: dto.geocoder,
        geocodedAt: dto.geocodedAt ? new Date(dto.geocodedAt) : new Date(),
      },
      select: LOCATION_SELECT,
    });
  }

  async explain(user: AuthUser, id: string, remarks: string) {
    const r = await this.record(user, id);
    const c = await this.writableCase(user, r.caseId);
    const row = await this.prisma.locationRecord.update({ where: { id }, data: { engineerRemarks: remarks.trim() || null, reviewStatus: r.reviewStatus ?? (r.verification === 'NEARBY' ? undefined : 'PENDING') }, select: LOCATION_SELECT });
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'location.explain', entity: 'location', entityId: id, metadata: { caseId: r.caseId } });
    return row;
  }

  async review(user: AuthUser, id: string, dto: ReviewLocationDto) {
    const r = await this.record(user, id);
    await this.access.forRead(user, r.caseId);
    const row = await this.prisma.locationRecord.update({ where: { id }, data: { reviewStatus: dto.decision, reviewNote: dto.note?.trim() || null, reviewedById: user.id, reviewedAt: new Date() }, select: LOCATION_SELECT });
    await this.audit.log({ organizationId: user.organizationId, userId: user.id, action: 'location.review', entity: 'location', entityId: id, metadata: { caseId: r.caseId, decision: dto.decision } });
    return row;
  }

  /** The location that represents the property in reports: last engineer correction/confirmation. */
  static propertyLocation<T extends { type: LocationType; createdAt: Date }>(records: T[]): T | null {
    const pick = (t: LocationType) => records.filter((r) => r.type === t).sort((a, b) => +b.createdAt - +a.createdAt)[0];
    return pick('MANUAL_CORRECTION') ?? pick('ENGINEER_CONFIRMED') ?? null;
  }
}

export type { Address };
