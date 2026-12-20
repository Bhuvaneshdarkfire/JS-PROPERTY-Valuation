import { ForbiddenException, HttpStatus, Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { AppError } from '../common/utils/errors';
import { ENGINEER_EDITABLE } from './case-status.machine';
import { AuditService } from '../audit/audit.service';

/**
 * Central authorization for case-scoped resources. Every case sub-resource
 * (property, inspection, measurements, drawings, attachments, valuation…)
 * goes through here, so org isolation and assignment checks live in one place.
 */
@Injectable()
export class CaseAccessService {
  constructor(private readonly prisma: PrismaService, private readonly audit: AuditService) {}

  /** Read access: admins see their organization's cases; engineers only cases assigned to them. */
  async forRead(user: AuthUser, caseId: string) {
    const c = await this.prisma.case.findFirst({ where: { id: caseId, organizationId: user.organizationId } });
    if (!c) throw new NotFoundException('Case not found');
    if (user.role === 'ENGINEER' && c.assignedToId !== user.id) throw new NotFoundException('Case not found');
    return c;
  }

  /**
   * Write access to inspection data: only the assigned engineer, only while the
   * case is editable. The first edit on an ASSIGNED case moves it to IN_PROGRESS.
   */
  async forEngineerWrite(user: AuthUser, caseId: string) {
    if (user.role !== 'ENGINEER') throw new ForbiddenException('Only the assigned engineer can edit inspection data');
    const c = await this.forRead(user, caseId);
    if (!ENGINEER_EDITABLE.includes(c.status))
      throw new AppError(HttpStatus.CONFLICT, 'CASE_LOCKED', `Case cannot be edited while ${c.status}`);
    if (c.status === 'ASSIGNED') {
      const updated = await this.prisma.$transaction(async (tx) => {
        const res = await tx.case.updateMany({ where: { id: c.id, status: 'ASSIGNED' }, data: { status: 'IN_PROGRESS', version: { increment: 1 } } });
        if (res.count === 1)
          await tx.statusHistory.create({
            data: { caseId: c.id, organizationId: c.organizationId, fromStatus: 'ASSIGNED', toStatus: 'IN_PROGRESS', changedById: user.id, comment: 'Inspection started' },
          });
        return tx.case.findUniqueOrThrow({ where: { id: c.id } });
      });
      await this.audit.log({ organizationId: c.organizationId, userId: user.id, action: 'case.status.start', entity: 'case', entityId: c.id });
      return updated;
    }
    return c;
  }
}
