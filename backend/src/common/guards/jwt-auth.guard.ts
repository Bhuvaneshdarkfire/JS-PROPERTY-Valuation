import { CanActivate, ExecutionContext, Injectable, UnauthorizedException } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { JwtService } from '@nestjs/jwt';
import { IS_PUBLIC, AuthUser } from '../decorators/auth.decorators';
import { PrismaService } from '../../prisma/prisma.service';

/**
 * Global guard: verifies the Bearer access token and confirms the user is
 * still active. Routes marked @Public() are skipped.
 */
@Injectable()
export class JwtAuthGuard implements CanActivate {
  constructor(
    private readonly reflector: Reflector,
    private readonly jwt: JwtService,
    private readonly prisma: PrismaService,
  ) {}

  async canActivate(ctx: ExecutionContext): Promise<boolean> {
    const isPublic = this.reflector.getAllAndOverride<boolean>(IS_PUBLIC, [ctx.getHandler(), ctx.getClass()]);
    if (isPublic) return true;

    const req = ctx.switchToHttp().getRequest();
    const header: string | undefined = req.headers.authorization;
    if (!header?.startsWith('Bearer ')) throw new UnauthorizedException('Missing access token');

    let payload: { sub: string; org: string; role: AuthUser['role']; email: string; iat: number };
    try {
      payload = await this.jwt.verifyAsync(header.slice(7));
    } catch {
      throw new UnauthorizedException('Invalid or expired access token');
    }

    const user = await this.prisma.user.findUnique({
      where: { id: payload.sub },
      select: { isActive: true, passwordChangedAt: true, organizationId: true },
    });
    if (!user || !user.isActive) throw new UnauthorizedException('Account disabled');
    // Tokens issued before a password change are invalid.
    if (user.passwordChangedAt && payload.iat * 1000 < user.passwordChangedAt.getTime() - 1000)
      throw new UnauthorizedException('Session expired, please sign in again');

    req.user = { id: payload.sub, organizationId: user.organizationId, role: payload.role, email: payload.email } satisfies AuthUser;
    return true;
  }
}
