import { Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { NotificationType } from '../generated/prisma/enums';
import { paginate, PaginationQueryDto } from '../common/dto/pagination.dto';
import { AuthUser } from '../common/decorators/auth.decorators';

export interface NotifyInput {
  organizationId: string;
  userIds: string[];
  type: NotificationType;
  title: string;
  body: string;
  caseId?: string;
}

/** In-app notifications (Phase 1). Push delivery can be layered on later. */
@Injectable()
export class NotificationsService {
  constructor(private readonly prisma: PrismaService) {}

  async notify(n: NotifyInput) {
    if (!n.userIds.length) return;
    await this.prisma.notification.createMany({
      data: n.userIds.map((userId) => ({ organizationId: n.organizationId, userId, type: n.type, title: n.title, body: n.body, caseId: n.caseId })),
    });
  }

  async notifyAdmins(organizationId: string, n: Omit<NotifyInput, 'organizationId' | 'userIds'>) {
    const admins = await this.prisma.user.findMany({ where: { organizationId, isActive: true, role: { code: 'ADMIN' } }, select: { id: true } });
    await this.notify({ ...n, organizationId, userIds: admins.map((a) => a.id) });
  }

  async list(user: AuthUser, q: PaginationQueryDto & { unreadOnly?: boolean }) {
    const where = { userId: user.id, ...(q.unreadOnly ? { readAt: null } : {}) };
    const [data, total, unread] = await Promise.all([
      this.prisma.notification.findMany({ where, orderBy: { createdAt: 'desc' }, skip: (q.page - 1) * q.limit, take: q.limit }),
      this.prisma.notification.count({ where }),
      this.prisma.notification.count({ where: { userId: user.id, readAt: null } }),
    ]);
    return { ...paginate(data, total, q), unreadCount: unread };
  }

  async markRead(user: AuthUser, id: string) {
    const res = await this.prisma.notification.updateMany({ where: { id, userId: user.id, readAt: null }, data: { readAt: new Date() } });
    if (!res.count && !(await this.prisma.notification.findFirst({ where: { id, userId: user.id } }))) throw new NotFoundException('Notification not found');
  }

  async markAllRead(user: AuthUser) {
    const res = await this.prisma.notification.updateMany({ where: { userId: user.id, readAt: null }, data: { readAt: new Date() } });
    return { updated: res.count };
  }
}
