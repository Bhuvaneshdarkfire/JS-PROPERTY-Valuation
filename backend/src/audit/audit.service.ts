import { Injectable, Logger } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';

export interface AuditEntry {
  organizationId?: string | null;
  userId?: string | null;
  action: string;
  entity: string;
  entityId?: string | null;
  metadata?: Record<string, unknown>;
  ip?: string;
  userAgent?: string;
}

@Injectable()
export class AuditService {
  private readonly logger = new Logger(AuditService.name);
  constructor(private readonly prisma: PrismaService) {}

  /** Writes an audit row. Failures are logged and never break the calling request. */
  async log(e: AuditEntry): Promise<void> {
    try {
      await this.prisma.auditLog.create({
        data: {
          organizationId: e.organizationId ?? null,
          userId: e.userId ?? null,
          action: e.action,
          entity: e.entity,
          entityId: e.entityId ?? null,
          metadata: (e.metadata ?? {}) as object,
          ipAddress: e.ip,
          userAgent: e.userAgent?.slice(0, 255),
        },
      });
    } catch (err) {
      this.logger.error(`Audit write failed for ${e.action}`, (err as Error).stack);
    }
  }
}
