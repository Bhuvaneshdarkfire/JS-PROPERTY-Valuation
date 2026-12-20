import { HttpStatus, Injectable, UnauthorizedException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { JwtService } from '@nestjs/jwt';
import * as argon2 from 'argon2';
import { randomUUID } from 'crypto';
import { PrismaService } from '../prisma/prisma.service';
import { AuditService } from '../audit/audit.service';
import { MailService } from '../mail/mail.service';
import { randomToken, sha256 } from '../common/utils/crypto.util';
import { AppError } from '../common/utils/errors';

const MAX_FAILED_LOGINS = 5;
const LOCK_MINUTES = 15;

export interface ClientMeta {
  ip?: string;
  userAgent?: string;
}

export interface TokenPair {
  accessToken: string;
  refreshToken: string;
  expiresIn: string;
}

@Injectable()
export class AuthService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly jwt: JwtService,
    private readonly config: ConfigService,
    private readonly audit: AuditService,
    private readonly mail: MailService,
  ) {}

  static hashPassword(password: string) {
    return argon2.hash(password, { type: argon2.argon2id });
  }

  async login(email: string, password: string, meta: ClientMeta) {
    const user = await this.prisma.user.findUnique({ where: { email }, include: { role: true } });
    // Constant-ish work even for unknown users to reduce user enumeration by timing.
    if (!user) {
      await argon2.hash(password).catch(() => undefined);
      throw new UnauthorizedException('Invalid email or password');
    }
    if (user.lockedUntil && user.lockedUntil > new Date())
      throw new AppError(HttpStatus.TOO_MANY_REQUESTS, 'ACCOUNT_LOCKED', 'Too many failed attempts. Try again later.');

    const ok = await argon2.verify(user.passwordHash, password);
    if (!ok) {
      const failed = user.failedLoginCount + 1;
      await this.prisma.user.update({
        where: { id: user.id },
        data: {
          failedLoginCount: failed >= MAX_FAILED_LOGINS ? 0 : failed,
          lockedUntil: failed >= MAX_FAILED_LOGINS ? new Date(Date.now() + LOCK_MINUTES * 60_000) : null,
        },
      });
      await this.audit.log({ organizationId: user.organizationId, userId: user.id, action: 'auth.login_failed', entity: 'user', entityId: user.id, ...meta });
      throw new UnauthorizedException('Invalid email or password');
    }
    if (!user.isActive) throw new UnauthorizedException('Account disabled');

    await this.prisma.user.update({ where: { id: user.id }, data: { failedLoginCount: 0, lockedUntil: null, lastLoginAt: new Date() } });
    await this.audit.log({ organizationId: user.organizationId, userId: user.id, action: 'auth.login', entity: 'user', entityId: user.id, ...meta });

    const tokens = await this.issueTokens(user.id, randomUUID(), meta);
    return { ...tokens, user: this.publicUser(user) };
  }

  /**
   * Refresh-token rotation. Each refresh token is single-use; presenting a
   * token that was already rotated revokes the whole token family (theft detection).
   */
  async refresh(refreshToken: string, meta: ClientMeta): Promise<TokenPair> {
    const hash = sha256(refreshToken);
    const existing = await this.prisma.refreshToken.findUnique({ where: { tokenHash: hash } });
    if (!existing) throw new UnauthorizedException('Invalid refresh token');

    if (existing.revokedAt) {
      await this.prisma.refreshToken.updateMany({ where: { familyId: existing.familyId, revokedAt: null }, data: { revokedAt: new Date() } });
      await this.audit.log({ userId: existing.userId, action: 'auth.refresh_reuse_detected', entity: 'refresh_token', entityId: existing.id, ...meta });
      throw new UnauthorizedException('Refresh token reuse detected; please sign in again');
    }
    if (existing.expiresAt < new Date()) throw new UnauthorizedException('Refresh token expired');

    const user = await this.prisma.user.findUnique({ where: { id: existing.userId } });
    if (!user?.isActive) throw new UnauthorizedException('Account disabled');

    // Revoke-then-issue in a transaction; the conditional update prevents two parallel refreshes from both succeeding.
    return this.prisma.$transaction(async (tx) => {
      const revoked = await tx.refreshToken.updateMany({ where: { id: existing.id, revokedAt: null }, data: { revokedAt: new Date() } });
      if (revoked.count !== 1) throw new UnauthorizedException('Refresh token already used');
      const pair = await this.issueTokens(user.id, existing.familyId, meta, tx);
      await tx.refreshToken.update({ where: { id: existing.id }, data: { replacedById: pair.refreshTokenId } });
      return { accessToken: pair.accessToken, refreshToken: pair.refreshToken, expiresIn: pair.expiresIn };
    });
  }

  async logout(refreshToken: string) {
    const existing = await this.prisma.refreshToken.findUnique({ where: { tokenHash: sha256(refreshToken) } });
    if (existing) await this.prisma.refreshToken.updateMany({ where: { familyId: existing.familyId, revokedAt: null }, data: { revokedAt: new Date() } });
  }

  /** Always succeeds from the caller's perspective, to avoid revealing which emails exist. */
  async forgotPassword(email: string, meta: ClientMeta) {
    const user = await this.prisma.user.findUnique({ where: { email } });
    if (!user || !user.isActive) return;
    const token = randomToken(32);
    const ttl = Number(this.config.get('PASSWORD_RESET_TTL_MINUTES') ?? 30);
    await this.prisma.passwordResetToken.updateMany({ where: { userId: user.id, usedAt: null }, data: { usedAt: new Date() } });
    await this.prisma.passwordResetToken.create({ data: { userId: user.id, tokenHash: sha256(token), expiresAt: new Date(Date.now() + ttl * 60_000) } });
    const base = this.config.get<string>('APP_RESET_URL') ?? '';
    await this.mail.send(
      user.email,
      'Reset your JS Property Valuation Platform password',
      `Hello ${user.fullName},\n\nUse the link below (or the code in the mobile app) to reset your password. It expires in ${ttl} minutes.\n\n${base}?token=${token}\n\nReset code: ${token}\n\nIf you did not request this, ignore this email.`,
    );
    await this.audit.log({ organizationId: user.organizationId, userId: user.id, action: 'auth.password_reset_requested', entity: 'user', entityId: user.id, ...meta });
  }

  async resetPassword(token: string, newPassword: string, meta: ClientMeta) {
    const row = await this.prisma.passwordResetToken.findUnique({ where: { tokenHash: sha256(token) } });
    if (!row || row.usedAt || row.expiresAt < new Date())
      throw new AppError(HttpStatus.BAD_REQUEST, 'INVALID_RESET_TOKEN', 'Reset link is invalid or has expired');
    const passwordHash = await AuthService.hashPassword(newPassword);
    await this.prisma.$transaction([
      this.prisma.passwordResetToken.update({ where: { id: row.id }, data: { usedAt: new Date() } }),
      this.prisma.user.update({ where: { id: row.userId }, data: { passwordHash, passwordChangedAt: new Date(), failedLoginCount: 0, lockedUntil: null } }),
      this.prisma.refreshToken.updateMany({ where: { userId: row.userId, revokedAt: null }, data: { revokedAt: new Date() } }),
    ]);
    await this.audit.log({ userId: row.userId, action: 'auth.password_reset', entity: 'user', entityId: row.userId, ...meta });
  }

  async changePassword(userId: string, current: string, next: string, meta: ClientMeta) {
    const user = await this.prisma.user.findUniqueOrThrow({ where: { id: userId } });
    if (!(await argon2.verify(user.passwordHash, current)))
      throw new AppError(HttpStatus.BAD_REQUEST, 'WRONG_PASSWORD', 'Current password is incorrect');
    await this.prisma.$transaction([
      this.prisma.user.update({ where: { id: userId }, data: { passwordHash: await AuthService.hashPassword(next), passwordChangedAt: new Date() } }),
      this.prisma.refreshToken.updateMany({ where: { userId, revokedAt: null }, data: { revokedAt: new Date() } }),
    ]);
    await this.audit.log({ organizationId: user.organizationId, userId, action: 'auth.password_changed', entity: 'user', entityId: userId, ...meta });
    const tokens = await this.issueTokens(userId, randomUUID(), meta);
    return { accessToken: tokens.accessToken, refreshToken: tokens.refreshToken, expiresIn: tokens.expiresIn };
  }

  async me(userId: string) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
      include: { role: true, engineerProfile: true, organization: { select: { id: true, name: true, code: true } } },
    });
    return { ...this.publicUser(user), engineerProfile: user.engineerProfile, organization: user.organization };
  }

  private publicUser(u: { id: string; email: string; fullName: string; phone: string | null; organizationId: string; role: { code: string } }) {
    return { id: u.id, email: u.email, fullName: u.fullName, phone: u.phone, organizationId: u.organizationId, role: u.role.code };
  }

  private async issueTokens(userId: string, familyId: string, meta: ClientMeta, tx: Pick<PrismaService, 'refreshToken' | 'user'> = this.prisma) {
    const user = await tx.user.findUniqueOrThrow({ where: { id: userId }, include: { role: true } });
    const expiresIn = this.config.get<string>('JWT_ACCESS_TTL') ?? '15m';
    const accessToken = await this.jwt.signAsync(
      { sub: user.id, org: user.organizationId, role: user.role.code, email: user.email },
      { expiresIn: expiresIn as any },
    );
    const refreshToken = randomToken();
    const days = Number(this.config.get('REFRESH_TOKEN_TTL_DAYS') ?? 30);
    const row = await tx.refreshToken.create({
      data: {
        userId,
        familyId,
        tokenHash: sha256(refreshToken),
        expiresAt: new Date(Date.now() + days * 86_400_000),
        ipAddress: meta.ip,
        userAgent: meta.userAgent?.slice(0, 255),
      },
    });
    return { accessToken, refreshToken, expiresIn, refreshTokenId: row.id };
  }
}
