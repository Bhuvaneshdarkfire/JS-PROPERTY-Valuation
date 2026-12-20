import { HttpStatus, Inject, Injectable, NotFoundException } from '@nestjs/common';
import { createHash, randomUUID } from 'crypto';
import { CaseStatus } from '../generated/prisma/client';
import { PrismaService } from '../prisma/prisma.service';
import { AuditService } from '../audit/audit.service';
import { CaseAccessService } from '../cases/case-access.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { AppError } from '../common/utils/errors';
import { STORAGE_PROVIDER, StorageProvider } from '../storage/storage.provider';
import { DrawingDoc } from '../drawings/drawing-geometry';
import { buildReportDocument, ReportLocation } from './report-document';
import { StampService } from '../locations/stamp.service';
import { LocationsService } from '../locations/locations.service';
import { addressLine, Address } from '../locations/address';
import { mapsConfig } from '../locations/maps-config';
import { isEmbeddableImage, renderPdf } from './pdf-renderer';

/** Statuses in which a report may be generated: only after the engineer has submitted. */
export const REPORTABLE: CaseStatus[] = ['SUBMITTED', 'UNDER_REVIEW', 'RESUBMITTED', 'APPROVED'];
const PHOTO_CATEGORIES = ['EXTERIOR_PHOTO', 'INTERIOR_PHOTO', 'SITE_PHOTO'] as const;
const MAX_PHOTOS = 48;
const versionSelect = { id: true, versionNo: true, sizeBytes: true, checksum: true, isFinal: true, caseStatus: true, createdAt: true, generatedBy: { select: { id: true, fullName: true } } } as const;

@Injectable()
export class ReportsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly access: CaseAccessService,
    private readonly audit: AuditService,
    @Inject(STORAGE_PROVIDER) private readonly storage: StorageProvider,
    private readonly stamps: StampService,
    private readonly locations: LocationsService,
  ) {}

  /** Property-location section built from stored location records only. */
  private async locationSection(
    data: { id: string; property: { latitude: unknown; longitude: unknown; addressLine1?: string | null; city?: string | null } | null; locations: { type: any; createdAt: Date; latitude: any; longitude: any; accuracyM: any; source: string; capturedAt: Date | null; confirmedAddress: unknown; detectedAddress: unknown; addressState: string; engineerRemarks: string | null; reviewStatus: string | null; isMock: boolean | null }[] },
  ): Promise<ReportLocation> {
    const p = data.property;
    const assigned = p?.latitude != null && p.longitude != null ? { latitude: p.latitude, longitude: p.longitude, address: [p.addressLine1, p.city].filter(Boolean).join(', ') || null } : null;
    const rec = LocationsService.propertyLocation(data.locations);
    const assignedPt = assigned ? { lat: Number(assigned.latitude), lng: Number(assigned.longitude) } : null;
    const v = rec ? this.locations.verify(Number(rec.latitude), Number(rec.longitude), rec.accuracyM != null ? Number(rec.accuracyM) : null, assignedPt) : null;
    const [photoCount, withLoc] = await Promise.all([
      this.prisma.attachment.count({ where: { caseId: data.id, deletedAt: null, category: { in: [...PHOTO_CATEGORIES] } } }),
      this.prisma.locationRecord.findMany({ where: { caseId: data.id, attachmentId: { not: null }, type: { in: ['PHOTO_CAPTURE', 'IMPORTED_EXIF'] }, attachment: { deletedAt: null } }, select: { attachmentId: true, latitude: true, longitude: true, accuracyM: true }, distinct: ['attachmentId'] }),
    ]);
    const mismatches = withLoc.filter((r) => this.locations.verify(Number(r.latitude), Number(r.longitude), r.accuracyM != null ? Number(r.accuracyM) : null, assignedPt).verification === 'MISMATCH').length;
    const cfg = mapsConfig(false);
    const map = rec && cfg.allowEmbed ? await this.stamps.mapImage(Number(rec.latitude), Number(rec.longitude), 440).catch(() => null) : null;
    return {
      assigned,
      property: rec
        ? {
            type: rec.type, latitude: rec.latitude, longitude: rec.longitude, accuracyM: rec.accuracyM, source: rec.source, capturedAt: rec.capturedAt,
            address: addressLine((rec.confirmedAddress ?? rec.detectedAddress) as Address | null), addressState: rec.addressState,
            verification: v?.verification ?? null, distanceM: v?.distanceM ?? null, engineerRemarks: rec.engineerRemarks, reviewStatus: rec.reviewStatus, isMock: rec.isMock,
          }
        : null,
      photoSummary: { withLocation: withLoc.length, without: Math.max(0, photoCount - withLoc.length), mismatches },
      map,
      mapAttribution: map ? cfg.attribution : null,
    };
  }

  /** Lists report versions. Engineers see final (approved) versions of their own cases only. */
  async list(user: AuthUser, caseId: string) {
    await this.access.forRead(user, caseId);
    return this.prisma.reportVersion.findMany({
      where: { report: { caseId }, ...(user.role === 'ENGINEER' ? { isFinal: true } : {}) },
      select: versionSelect,
      orderBy: { versionNo: 'desc' },
    });
  }

  /** Renders a new immutable PDF version from current case data. Admin only (enforced by the controller). */
  async generate(user: AuthUser, caseId: string) {
    const c = await this.access.forRead(user, caseId);
    if (!REPORTABLE.includes(c.status))
      throw new AppError(HttpStatus.CONFLICT, 'NOT_REPORTABLE', `A report can only be generated after submission (case is ${c.status})`);

    const data = await this.prisma.case.findUniqueOrThrow({
      where: { id: caseId },
      include: {
        organization: true,
        property: true,
        inspection: true,
        valuation: true,
        measurements: { orderBy: [{ sortOrder: 'asc' }, { createdAt: 'asc' }] },
        drawings: { orderBy: { createdAt: 'asc' } },
        financeCompany: { select: { name: true, displayName: true, ticketPrefix: true, branchName: true } },
        caseType: { select: { name: true } },
        attachments: {
          where: { deletedAt: null, category: { in: [...PHOTO_CATEGORIES] }, mimeType: { in: ['image/jpeg', 'image/png'] } },
          orderBy: [{ sortOrder: 'asc' }, { createdAt: 'asc' }],
          take: MAX_PHOTOS,
          include: { locations: { where: { type: { in: ['PHOTO_CAPTURE', 'IMPORTED_EXIF'] } }, orderBy: { createdAt: 'asc' }, take: 1 } },
        },
        locations: { where: { type: { in: ['ENGINEER_CONFIRMED', 'MANUAL_CORRECTION'] } }, orderBy: { createdAt: 'asc' } },
        assignedTo: { select: { fullName: true, email: true, phone: true, engineerProfile: true } },
        reviewComments: { orderBy: { createdAt: 'asc' }, include: { author: { select: { fullName: true } } } },
        statusHistory: { where: { toStatus: 'APPROVED' }, orderBy: { createdAt: 'desc' }, take: 1, include: { changedBy: { select: { fullName: true } } } },
      },
    });

    const settings = (data.organization.settings ?? {}) as Record<string, any>;
    const stamped = settings.reportStampedPhotos === true || process.env.REPORT_STAMPED_PHOTOS === 'true';
    const photos = [];
    for (const a of data.attachments) {
      try {
        const loc = a.locations[0];
        let image = await this.storage.readBuffer(a.storageKey);
        let mime = a.mimeType;
        if (stamped) {
          const s = await this.stamps.render(user, a.id).catch(() => null);
          if (s) [image, mime] = [s, 'image/jpeg'];
        }
        // Coordinates come from the photo's stored location record (identical to the attachment columns).
        if (isEmbeddableImage(image))
          photos.push({
            caption: a.caption, category: a.category, image, mime, photoCategory: a.photoCategory, photoSubcategory: a.photoSubcategory, floor: a.floor, room: a.room,
            capturedAt: loc?.capturedAt ?? a.capturedAt, latitude: loc?.latitude ?? a.latitude, longitude: loc?.longitude ?? a.longitude,
            accuracyM: loc?.accuracyM ?? a.gpsAccuracy, locationSource: loc?.source ?? null, locationType: loc?.type ?? null,
          });
      } catch {
        // A missing file must not block the report; it is simply omitted.
      }
    }
    let logo: Buffer | null = null;
    if (data.organization.logoKey) logo = await this.storage.readBuffer(data.organization.logoKey).catch(() => null);
    if (logo && !isEmbeddableImage(logo)) logo = null;

    const isFinal = c.status === 'APPROVED';
    const nextNo = ((await this.prisma.report.findUnique({ where: { caseId } }))?.latestVersion ?? 0) + 1;
    const definition = buildReportDocument({
      organization: { ...data.organization, logo, settings: (data.organization.settings ?? {}) as Record<string, any> },
      caseInfo: data,
      property: data.property,
      inspection: data.inspection,
      valuation: data.valuation,
      measurements: data.measurements,
      drawings: data.drawings.map((d) => ({ name: d.name, data: d.data as unknown as DrawingDoc, totalArea: d.totalArea, areaUnit: d.areaUnit })),
      photos,
      location: await this.locationSection(data),
      financeCompany: data.financeCompany,
      engineer: data.assignedTo ? { fullName: data.assignedTo.fullName, email: data.assignedTo.email, phone: data.assignedTo.phone, profile: data.assignedTo.engineerProfile } : null,
      approval: { approvedAt: data.approvedAt, submittedAt: data.submittedAt, approvedBy: data.statusHistory[0]?.changedBy.fullName ?? null },
      reviewComments: data.reviewComments.map((r) => ({ comment: r.comment, author: r.author.fullName, createdAt: r.createdAt, section: r.section })),
      versionNo: nextNo,
      isFinal,
      generatedAt: new Date(),
      generatedBy: (await this.prisma.user.findUnique({ where: { id: user.id }, select: { fullName: true } }))?.fullName ?? user.email,
    });
    const pdf = await renderPdf(definition);
    const key = `org/${c.organizationId}/cases/${caseId}/reports/${randomUUID()}.pdf`;
    await this.storage.upload(key, pdf, 'application/pdf');

    try {
      const version = await this.prisma.$transaction(async (tx) => {
        const report = await tx.report.upsert({
          where: { caseId },
          create: { caseId, organizationId: c.organizationId, latestVersion: 1 },
          update: { latestVersion: { increment: 1 } },
        });
        return tx.reportVersion.create({
          data: {
            reportId: report.id,
            versionNo: report.latestVersion,
            storageKey: key,
            sizeBytes: pdf.length,
            checksum: createHash('sha256').update(pdf).digest('hex'),
            isFinal,
            caseStatus: c.status,
            generatedById: user.id,
          },
          select: versionSelect,
        });
      });
      await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'report.generate', entity: 'case', entityId: caseId, metadata: { versionNo: version.versionNo, isFinal } });
      return version;
    } catch (e) {
      await this.storage.delete(key).catch(() => undefined);
      throw e;
    }
  }

  async open(user: AuthUser, versionId: string) {
    const v = await this.prisma.reportVersion.findUnique({ where: { id: versionId }, include: { report: { select: { caseId: true } } } });
    if (!v) throw new NotFoundException('Report not found');
    const c = await this.access.forRead(user, v.report.caseId).catch(() => {
      throw new NotFoundException('Report not found');
    });
    if (user.role === 'ENGINEER' && !v.isFinal) throw new NotFoundException('Report not found');
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'report.download', entity: 'report_version', entityId: v.id });
    return { meta: v, referenceNo: c.referenceNo, stream: await this.storage.read(v.storageKey) };
  }
}
