import { BadRequestException, HttpStatus, Injectable } from '@nestjs/common';
import { LOCATION_SELECT } from '../locations/locations.service';
import { PrismaService } from '../prisma/prisma.service';
import { AuditService } from '../audit/audit.service';
import { NotificationsService } from '../notifications/notifications.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { AppError } from '../common/utils/errors';
import { paginate } from '../common/dto/pagination.dto';
import { Prisma } from '../generated/prisma/client';
import { CaseStatus, NotificationType } from '../generated/prisma/enums';
import { AssignCaseDto, CaseQueryDto, CreateCaseDto, ReviewCommentDto, TransitionDto, UpdateCaseDto } from './dto/case.dto';
import { availableActions, CaseAction, checkTransition } from './case-status.machine';
import { CaseAccessService } from './case-access.service';
import { submissionProblems } from './submission.rules';
import { FinanceCompaniesService } from '../finance-companies/finance-companies.service';
import { CASE_TYPE_BRIEF, CaseTypesService } from '../case-types/case-types.service';
import { PhotoRulesService } from '../attachments/photo-rules.service';

const PROPERTY_FIELDS = ['propertyType', 'addressLine1', 'addressLine2', 'locality', 'city', 'district', 'state', 'pincode', 'ownerName', 'ownerPhone'] as const;
const PHOTO_CATEGORIES = ['EXTERIOR_PHOTO', 'INTERIOR_PHOTO', 'SITE_PHOTO'] as const;

const userBrief = { select: { id: true, fullName: true, email: true } } as const;
const companyBrief = { select: { id: true, name: true, displayName: true, ticketPrefix: true } } as const;
const caseTypeBrief = CASE_TYPE_BRIEF;

@Injectable()
export class CasesService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly access: CaseAccessService,
    private readonly audit: AuditService,
    private readonly notifications: NotificationsService,
    private readonly finance: FinanceCompaniesService,
    private readonly photoRules: PhotoRulesService,
    private readonly caseTypes: CaseTypesService,
  ) {}

  // ───────────── Queries ─────────────

  async list(user: AuthUser, q: CaseQueryDto) {
    const where: Prisma.CaseWhereInput = { organizationId: user.organizationId };
    if (user.role === 'ENGINEER') where.assignedToId = user.id;
    else if (q.assignedToId) where.assignedToId = q.assignedToId;
    if (q.status?.length) where.status = { in: q.status };
    if (q.priority) where.priority = q.priority;
    if (q.financeCompanyId) where.financeCompanyId = q.financeCompanyId === 'none' ? null : q.financeCompanyId;
    if (q.caseTypeId) where.caseTypeId = q.caseTypeId === 'none' ? null : q.caseTypeId;
    if (q.assignedFrom || q.assignedTo)
      where.assignedAt = {
        ...(q.assignedFrom ? { gte: new Date(q.assignedFrom) } : {}),
        ...(q.assignedTo ? { lte: endOfDay(q.assignedTo) } : {}),
      };
    const and: Prisma.CaseWhereInput[] = [];
    if (q.search) {
      const s = { contains: q.search, mode: 'insensitive' as const };
      and.push({ OR: [{ referenceNo: s }, { title: s }, { clientName: s }, { applicantName: s }, { financeReference: s }, { loanReference: s }, { financeCompany: { is: { name: s } } }, { caseType: { is: { name: s } } }, { property: { is: { ownerName: s } } }, { property: { is: { addressLine1: s } } }] });
    }
    if (q.propertyType) and.push({ property: { is: { propertyType: q.propertyType } } });
    if (q.location) {
      const s = { contains: q.location, mode: 'insensitive' as const };
      and.push({ property: { is: { OR: [{ city: s }, { locality: s }, { addressLine1: s }, { district: s }, { pincode: s }] } } });
    }
    if (and.length) where.AND = and;

    const [rows, total] = await Promise.all([
      this.prisma.case.findMany({
        where,
        orderBy: [{ [q.sort]: q.sort === 'assignedAt' || q.sort === 'dueDate' ? { sort: q.order, nulls: 'last' } : q.order }, { id: 'asc' }],
        skip: (q.page - 1) * q.limit,
        take: q.limit,
        include: {
          assignedTo: userBrief,
          financeCompany: companyBrief,
          caseType: caseTypeBrief,
          property: { select: { propertyType: true, addressLine1: true, locality: true, city: true, ownerName: true, latitude: true, longitude: true } },
          _count: { select: { attachments: { where: { deletedAt: null } }, measurements: true, reviewComments: { where: { resolvedAt: null } } } },
        },
      }),
      this.prisma.case.count({ where }),
    ]);
    return paginate(rows, total, q);
  }

  async get(user: AuthUser, id: string) {
    await this.access.forRead(user, id);
    const c = await this.prisma.case.findUniqueOrThrow({
      where: { id },
      include: {
        assignedTo: userBrief,
        createdBy: userBrief,
        financeCompany: companyBrief,
        caseType: caseTypeBrief,
        property: true,
        inspection: true,
        measurements: { orderBy: [{ sortOrder: 'asc' }, { createdAt: 'asc' }] },
        drawings: { orderBy: { createdAt: 'asc' } },
        attachments: {
          where: { deletedAt: null },
          orderBy: [{ sortOrder: 'asc' }, { createdAt: 'asc' }],
          omit: { storageKey: true },
          include: { locations: { where: { type: { in: ['PHOTO_CAPTURE', 'IMPORTED_EXIF', 'IMPORTED_OCR'] } }, select: LOCATION_SELECT, orderBy: { createdAt: 'asc' } } },
        },
        locations: { where: { attachmentId: null }, select: LOCATION_SELECT, orderBy: { createdAt: 'asc' } },
        valuation: true,
        report: { include: { versions: { where: user.role === 'ENGINEER' ? { isFinal: true } : {}, orderBy: { versionNo: 'desc' }, omit: { storageKey: true }, include: { generatedBy: { select: { id: true, fullName: true } } } } } },
        reviewComments: { orderBy: { createdAt: 'desc' }, include: { author: userBrief } },
      },
    });
    const need = await this.photoRules.requirementsFor(c.organizationId, c.financeCompanyId, c.property?.propertyType ?? null, c.createdAt);
    const photoRequirements = [...need].map(([categoryId, minCount]) => ({ categoryId, minCount }));
    return { ...c, availableActions: availableActions(c.status, user.role), photoRequirements };
  }

  async history(user: AuthUser, id: string) {
    await this.access.forRead(user, id);
    return this.prisma.statusHistory.findMany({ where: { caseId: id }, orderBy: { createdAt: 'asc' }, include: { changedBy: userBrief } });
  }

  // ───────────── Admin mutations ─────────────

  async create(user: AuthUser, dto: CreateCaseDto) {
    const { dueDate, referenceNo, title, purpose, priority, instructions, financeCompanyId, applicantName, financeReference, loanReference } = dto;
    const caseTypeId = await this.caseTypes.resolveForCase(user.organizationId, dto.caseTypeId);
    let { assignedToId, clientName } = dto;
    const property = pick(dto, PROPERTY_FIELDS);
    if (financeCompanyId) {
      const company = await this.finance.activeCompany(user.organizationId, financeCompanyId);
      if (!applicantName?.trim()) throw new AppError(HttpStatus.BAD_REQUEST, 'APPLICANT_REQUIRED', 'Applicant name is required for finance company cases');
      if (referenceNo) throw new AppError(HttpStatus.BAD_REQUEST, 'TICKET_AUTO', 'The ticket ID is generated automatically for finance company cases; leave referenceNo empty');
      clientName ??= company.displayName ?? company.name;
      if (!assignedToId && dto.autoAssign) {
        const { recommendedId } = await this.finance.eligibleEngineers(user, financeCompanyId);
        if (!recommendedId) throw new AppError(HttpStatus.UNPROCESSABLE_ENTITY, 'NO_ELIGIBLE_ENGINEER', `No active engineer is mapped to ${company.name}`);
        assignedToId = recommendedId;
      }
    } else if (dto.autoAssign && !assignedToId) {
      throw new AppError(HttpStatus.BAD_REQUEST, 'AUTO_ASSIGN_NEEDS_COMPANY', 'Automatic assignment needs a finance company');
    }
    if (assignedToId) {
      await this.assertEngineer(user.organizationId, assignedToId);
      if (dto.linkEngineer && financeCompanyId) await this.finance.linkEngineer(user, financeCompanyId, assignedToId);
      await this.finance.assertEligible(financeCompanyId ?? null, assignedToId);
    }

    const created = await this.prisma.$transaction(async (tx) => {
      // Ticket number and case row commit (or roll back) together.
      const ticket = financeCompanyId ? await this.finance.issueTicket(tx, user.organizationId, financeCompanyId, applicantName) : null;
      const ref = ticket?.ticketId ?? referenceNo ?? (await this.nextReference(tx, user.organizationId));
      const c = await tx.case.create({
        data: {
          organizationId: user.organizationId,
          referenceNo: ref,
          financeCompanyId,
          caseTypeId,
          ticketSeq: ticket?.seq,
          applicantName: applicantName?.trim(),
          financeReference,
          loanReference,
          title,
          clientName,
          purpose,
          priority,
          instructions,
          dueDate: dueDate ? new Date(dueDate) : undefined,
          createdById: user.id,
          status: assignedToId ? 'ASSIGNED' : 'NEW',
          assignedToId,
          assignedAt: assignedToId ? new Date() : undefined,
          property: { create: { organizationId: user.organizationId, ...property } },
        },
      });
      await tx.statusHistory.create({ data: { caseId: c.id, organizationId: c.organizationId, toStatus: 'NEW', changedById: user.id, comment: 'Case created' } });
      if (assignedToId)
        await tx.statusHistory.create({ data: { caseId: c.id, organizationId: c.organizationId, fromStatus: 'NEW', toStatus: 'ASSIGNED', changedById: user.id, comment: dto.autoAssign && !dto.assignedToId ? 'Auto-assigned on creation (least workload)' : 'Assigned on creation' } });
      return c;
    });

    await this.audit.log({ organizationId: user.organizationId, userId: user.id, action: 'case.create', entity: 'case', entityId: created.id, metadata: { referenceNo: created.referenceNo, financeCompanyId: created.financeCompanyId, caseTypeId: created.caseTypeId, autoAssigned: !!(dto.autoAssign && !dto.assignedToId) } });
    if (assignedToId) await this.notifyAssigned(created.organizationId, assignedToId, created.id, created.referenceNo);
    return this.get(user, created.id);
  }

  async update(user: AuthUser, id: string, dto: UpdateCaseDto) {
    const c = await this.access.forRead(user, id);
    if (['APPROVED', 'REJECTED', 'CANCELLED'].includes(c.status))
      throw new AppError(HttpStatus.CONFLICT, 'CASE_LOCKED', `Case cannot be edited while ${c.status}`);
    if (dto.assignedToId !== undefined) throw new BadRequestException('Use POST /cases/:id/assign to change the assignee');
    if (c.ticketSeq != null) {
      // Ticket IDs are permanent: renaming the applicant or the company never changes them.
      if (dto.referenceNo !== undefined && dto.referenceNo !== c.referenceNo) throw new AppError(HttpStatus.CONFLICT, 'TICKET_LOCKED', 'The ticket ID of a finance company case cannot be changed');
      if (dto.financeCompanyId !== undefined && dto.financeCompanyId !== c.financeCompanyId) throw new AppError(HttpStatus.CONFLICT, 'TICKET_LOCKED', 'The finance company cannot be changed after a ticket ID was issued');
    } else if (dto.financeCompanyId && dto.financeCompanyId !== c.financeCompanyId) {
      // Linking a legacy case keeps its existing reference number; no ticket is issued retroactively.
      await this.finance.activeCompany(c.organizationId, dto.financeCompanyId);
      if (c.assignedToId) await this.finance.assertEligible(dto.financeCompanyId, c.assignedToId);
    }
    // Changing the type is allowed while the case is open; it never alters recorded inspection data.
    if (dto.caseTypeId && dto.caseTypeId !== c.caseTypeId) await this.caseTypes.resolveForCase(c.organizationId, dto.caseTypeId);
    const property = pick(dto, PROPERTY_FIELDS);
    await this.prisma.case.update({
      where: { id },
      data: {
        referenceNo: c.ticketSeq != null ? undefined : dto.referenceNo,
        financeCompanyId: c.ticketSeq != null ? undefined : dto.financeCompanyId,
        caseTypeId: dto.caseTypeId,
        applicantName: dto.applicantName,
        financeReference: dto.financeReference,
        loanReference: dto.loanReference,
        title: dto.title,
        clientName: dto.clientName,
        purpose: dto.purpose,
        priority: dto.priority,
        instructions: dto.instructions,
        dueDate: dto.dueDate ? new Date(dto.dueDate) : undefined,
        version: { increment: 1 },
        ...(Object.keys(property).length
          ? { property: { upsert: { create: { organizationId: c.organizationId, ...property }, update: { ...property, version: { increment: 1 } } } } }
          : {}),
      },
    });
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'case.update', entity: 'case', entityId: id, metadata: { fields: Object.keys(dto) } });
    return this.get(user, id);
  }

  async assign(user: AuthUser, id: string, dto: AssignCaseDto) {
    const c = await this.access.forRead(user, id);
    const check = checkTransition('assign', c.status, user.role);
    if (!check.ok) throw new AppError(HttpStatus.CONFLICT, 'INVALID_TRANSITION', check.reason);
    const engineer = await this.assertEngineer(user.organizationId, dto.engineerId);
    if (dto.linkEngineer && c.financeCompanyId) await this.finance.linkEngineer(user, c.financeCompanyId, engineer.id);
    await this.finance.assertEligible(c.financeCompanyId, engineer.id);
    if (c.assignedToId === engineer.id && c.status === 'ASSIGNED') return this.get(user, id);

    await this.prisma.$transaction(async (tx) => {
      const res = await tx.case.updateMany({
        where: { id, version: c.version },
        data: { assignedToId: engineer.id, assignedAt: new Date(), status: 'ASSIGNED', version: { increment: 1 } },
      });
      if (res.count !== 1) throw new AppError(HttpStatus.CONFLICT, 'VERSION_CONFLICT', 'Case was modified by someone else; reload and retry');
      await tx.statusHistory.create({
        data: {
          caseId: id,
          organizationId: c.organizationId,
          fromStatus: c.status,
          toStatus: 'ASSIGNED',
          changedById: user.id,
          comment: dto.comment ?? `Assigned to ${engineer.fullName}${c.assignedToId ? ' (reassigned)' : ''}`,
        },
      });
    });
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'case.assign', entity: 'case', entityId: id, metadata: { from: c.assignedToId, to: engineer.id } });
    await this.notifyAssigned(c.organizationId, engineer.id, id, c.referenceNo);
    return this.get(user, id);
  }

  // ───────────── Workflow ─────────────

  async transition(user: AuthUser, id: string, dto: TransitionDto) {
    const c = await this.access.forRead(user, id);
    if (dto.expectedVersion && dto.expectedVersion !== c.version)
      throw new AppError(HttpStatus.CONFLICT, 'VERSION_CONFLICT', 'Case was modified; reload and retry', { currentVersion: c.version });
    const check = checkTransition(dto.action, c.status, user.role, dto.comment);
    if (!check.ok) throw new AppError(HttpStatus.CONFLICT, 'INVALID_TRANSITION', check.reason);

    if (dto.action === 'submit' || dto.action === 'resubmit') {
      const problems = await this.submissionProblems(id);
      if (problems.length) throw new AppError(HttpStatus.UNPROCESSABLE_ENTITY, 'INCOMPLETE_CASE', 'Case is incomplete', problems);
    }

    const now = new Date();
    await this.prisma.$transaction(async (tx) => {
      const res = await tx.case.updateMany({
        where: { id, version: c.version, status: c.status },
        data: {
          status: check.to,
          version: { increment: 1 },
          ...(check.to === 'SUBMITTED' || check.to === 'RESUBMITTED' ? { submittedAt: now } : {}),
          ...(check.to === 'APPROVED' ? { approvedAt: now } : {}),
        },
      });
      if (res.count !== 1) throw new AppError(HttpStatus.CONFLICT, 'VERSION_CONFLICT', 'Case was modified by someone else; reload and retry');
      await tx.statusHistory.create({
        data: { caseId: id, organizationId: c.organizationId, fromStatus: c.status, toStatus: check.to, changedById: user.id, comment: dto.comment },
      });
      if (dto.action === 'request_correction' || dto.action === 'reject')
        await tx.reviewComment.create({ data: { caseId: id, organizationId: c.organizationId, authorId: user.id, section: 'decision', comment: dto.comment! } });
      if (dto.action === 'approve')
        await tx.reviewComment.updateMany({ where: { caseId: id, resolvedAt: null }, data: { resolvedAt: now } });
    });

    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: `case.status.${dto.action}`, entity: 'case', entityId: id, metadata: { from: c.status, to: check.to } });
    await this.notifyTransition(dto.action, c.organizationId, id, c.referenceNo, c.assignedToId, dto.comment);
    return this.get(user, id);
  }

  async submissionProblems(caseId: string) {
    const c = await this.prisma.case.findUniqueOrThrow({
      where: { id: caseId },
      select: {
        organizationId: true,
        financeCompanyId: true,
        createdAt: true,
        property: { select: { propertyType: true, addressLine1: true, ownerName: true } },
        inspection: { select: { inspectedAt: true, constructionType: true, buildingCondition: true, constructionStage: true } },
        caseType: { select: { name: true, requireStage: true } },
        _count: { select: { measurements: true, attachments: { where: { deletedAt: null, category: { in: [...PHOTO_CATEGORIES] } } } } },
      },
    });
    const base = submissionProblems({ property: c.property, inspection: c.inspection, caseType: c.caseType, measurementCount: c._count.measurements, photoCount: c._count.attachments });
    const extra = await this.photoRules.missing(caseId, c.organizationId, c.financeCompanyId, c.property?.propertyType ?? null, c.createdAt);
    return [...base, ...extra.map((m) => `${m.label}: ${m.required} photo${m.required === 1 ? '' : 's'} required (${m.have} taken)`)];
  }

  async addReviewComment(user: AuthUser, id: string, dto: ReviewCommentDto) {
    const c = await this.access.forRead(user, id);
    const row = await this.prisma.reviewComment.create({
      data: { caseId: id, organizationId: c.organizationId, authorId: user.id, section: dto.section, comment: dto.comment },
      include: { author: userBrief },
    });
    await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'case.review_comment', entity: 'case', entityId: id });
    return row;
  }

  async resolveReviewComment(user: AuthUser, caseId: string, commentId: string) {
    await this.access.forRead(user, caseId);
    const res = await this.prisma.reviewComment.updateMany({ where: { id: commentId, caseId, resolvedAt: null }, data: { resolvedAt: new Date() } });
    return { updated: res.count };
  }

  // ───────────── Helpers ─────────────

  private async assertEngineer(organizationId: string, userId: string) {
    const u = await this.prisma.user.findFirst({ where: { id: userId, organizationId, isActive: true, role: { code: 'ENGINEER' } } });
    if (!u) throw new AppError(HttpStatus.BAD_REQUEST, 'INVALID_ENGINEER', 'Engineer not found or inactive');
    return u;
  }

  /** Next reference number for the organization and year, e.g. DPB-2026-00042. */
  private async nextReference(tx: Prisma.TransactionClient, organizationId: string) {
    const org = await tx.organization.findUniqueOrThrow({ where: { id: organizationId }, select: { code: true } });
    const prefix = `${org.code}-${new Date().getFullYear()}-`;
    // Serialize reference generation per organization for the duration of the transaction.
    await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtext(${organizationId}))`;
    const last = await tx.case.findFirst({ where: { organizationId, referenceNo: { startsWith: prefix } }, orderBy: { referenceNo: 'desc' }, select: { referenceNo: true } });
    const n = last ? parseInt(last.referenceNo.slice(prefix.length), 10) || 0 : 0;
    return `${prefix}${String(n + 1).padStart(5, '0')}`;
  }

  private notifyAssigned(organizationId: string, engineerId: string, caseId: string, ref: string) {
    return this.notifications.notify({ organizationId, userIds: [engineerId], caseId, type: 'CASE_ASSIGNED', title: 'New case assigned', body: `Case ${ref} has been assigned to you.` });
  }

  private async notifyTransition(action: CaseAction, organizationId: string, caseId: string, ref: string, engineerId: string | null, comment?: string) {
    const toEngineer: Partial<Record<CaseAction, [NotificationType, string, string]>> = {
      request_correction: ['CORRECTION_REQUESTED', 'Corrections requested', `Case ${ref} needs corrections: ${comment ?? ''}`],
      approve: ['CASE_APPROVED', 'Case approved', `Case ${ref} has been approved.`],
      reject: ['CASE_REJECTED', 'Case rejected', `Case ${ref} was rejected: ${comment ?? ''}`],
    };
    const e = toEngineer[action];
    if (e && engineerId) await this.notifications.notify({ organizationId, userIds: [engineerId], caseId, type: e[0], title: e[1], body: e[2] });
    if (action === 'submit' || action === 'resubmit')
      await this.notifications.notifyAdmins(organizationId, { caseId, type: 'CASE_SUBMITTED', title: action === 'submit' ? 'Case submitted' : 'Case resubmitted', body: `Case ${ref} is ready for review.` });
  }
}

function pick<T extends object, K extends readonly (keyof T)[]>(obj: T, keys: K) {
  const out: Partial<Pick<T, K[number]>> = {};
  for (const k of keys) if (obj[k] !== undefined) (out as any)[k] = obj[k];
  return out;
}

function endOfDay(iso: string) {
  const d = new Date(iso);
  if (/^\d{4}-\d{2}-\d{2}$/.test(iso)) d.setUTCHours(23, 59, 59, 999);
  return d;
}

export type { CaseStatus };
