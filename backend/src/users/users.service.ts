import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { AuditService } from '../audit/audit.service';
import { AuthService } from '../auth/auth.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { paginate, PaginationQueryDto } from '../common/dto/pagination.dto';
import { Prisma } from '../generated/prisma/client';

const select = { id: true, email: true, fullName: true, phone: true, isActive: true, lastLoginAt: true, createdAt: true, role: { select: { code: true } } } satisfies Prisma.UserSelect;

@Injectable()
export class UsersService {
  constructor(private readonly prisma: PrismaService, private readonly audit: AuditService) {}

  async list(admin: AuthUser, q: PaginationQueryDto) {
    const where: Prisma.UserWhereInput = { organizationId: admin.organizationId };
    if (q.search) where.OR = [{ fullName: { contains: q.search, mode: 'insensitive' } }, { email: { contains: q.search, mode: 'insensitive' } }];
    const [rows, total] = await Promise.all([
      this.prisma.user.findMany({ where, select, orderBy: { createdAt: q.order }, skip: (q.page - 1) * q.limit, take: q.limit }),
      this.prisma.user.count({ where }),
    ]);
    return paginate(rows, total, q);
  }

  async createAdmin(admin: AuthUser, dto: { email: string; fullName: string; phone?: string; password: string }) {
    const role = await this.prisma.role.findUniqueOrThrow({ where: { code: 'ADMIN' } });
    const u = await this.prisma.user.create({
      data: { organizationId: admin.organizationId, roleId: role.id, email: dto.email, fullName: dto.fullName, phone: dto.phone, passwordHash: await AuthService.hashPassword(dto.password) },
      select,
    });
    await this.audit.log({ organizationId: admin.organizationId, userId: admin.id, action: 'user.create_admin', entity: 'user', entityId: u.id });
    return u;
  }

  updateProfile(user: AuthUser, dto: { fullName?: string; phone?: string }) {
    return this.prisma.user.update({ where: { id: user.id }, data: dto, select });
  }

  async setActive(admin: AuthUser, id: string, isActive: boolean) {
    if (id === admin.id && !isActive) throw new BadRequestException('You cannot deactivate your own account');
    const res = await this.prisma.user.updateMany({ where: { id, organizationId: admin.organizationId }, data: { isActive } });
    if (!res.count) throw new NotFoundException('User not found');
    if (!isActive) await this.prisma.refreshToken.updateMany({ where: { userId: id, revokedAt: null }, data: { revokedAt: new Date() } });
    await this.audit.log({ organizationId: admin.organizationId, userId: admin.id, action: isActive ? 'user.activate' : 'user.deactivate', entity: 'user', entityId: id });
    return this.prisma.user.findUniqueOrThrow({ where: { id }, select });
  }
}
