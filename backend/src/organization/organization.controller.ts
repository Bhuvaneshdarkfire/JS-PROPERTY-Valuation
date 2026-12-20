import { Body, Controller, Get, Patch, Post, Query, Res, StreamableFile, UploadedFile, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { ApiBearerAuth, ApiConsumes, ApiTags } from '@nestjs/swagger';
import { memoryStorage } from 'multer';
import type { Response } from 'express';
import { AuthUser, CurrentUser, Roles } from '../common/decorators/auth.decorators';
import { AuditQueryDto, UpdateOrganizationDto } from './organization.dto';
import { OrganizationService } from './organization.service';

@ApiTags('Organization') @ApiBearerAuth() @Roles('ADMIN')
@Controller()
export class OrganizationController {
  constructor(private readonly svc: OrganizationService) {}

  @Get('organization') get(@CurrentUser() u: AuthUser) { return this.svc.get(u); }
  @Patch('organization') update(@CurrentUser() u: AuthUser, @Body() dto: UpdateOrganizationDto) { return this.svc.update(u, dto); }

  @Post('organization/logo')
  @ApiConsumes('multipart/form-data')
  @UseInterceptors(FileInterceptor('file', { storage: memoryStorage(), limits: { fileSize: 2 * 1024 * 1024, files: 1, fields: 0 } }))
  setLogo(@CurrentUser() u: AuthUser, @UploadedFile() file: Express.Multer.File) { return this.svc.setLogo(u, file); }

  @Get('organization/logo')
  async logo(@CurrentUser() u: AuthUser, @Res({ passthrough: true }) res: Response) {
    const l = await this.svc.logo(u);
    res.set({ 'Content-Type': l.mime, 'Content-Length': String(l.size), 'Cache-Control': 'private, max-age=60', 'X-Content-Type-Options': 'nosniff' });
    return new StreamableFile(l.stream);
  }

  @Get('audit-logs') auditLogs(@CurrentUser() u: AuthUser, @Query() q: AuditQueryDto) { return this.svc.auditLogs(u, q); }
}
