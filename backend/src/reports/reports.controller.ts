import { Controller, Get, Param, ParseUUIDPipe, Post, Query, Res, StreamableFile } from '@nestjs/common';
import { ApiBearerAuth, ApiQuery, ApiTags } from '@nestjs/swagger';
import type { Response } from 'express';
import { AuthUser, CurrentUser, Roles } from '../common/decorators/auth.decorators';
import { ReportsService } from './reports.service';

@ApiTags('Reports')
@ApiBearerAuth()
@Controller()
export class ReportsController {
  constructor(private readonly svc: ReportsService) {}

  @Get('cases/:caseId/reports')
  list(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string) {
    return this.svc.list(u, caseId);
  }

  /** Generates a new PDF version (draft until the case is approved, then final). */
  @Post('cases/:caseId/reports')
  @Roles('ADMIN')
  generate(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string) {
    return this.svc.generate(u, caseId);
  }

  @Get('reports/versions/:id/content')
  @ApiQuery({ name: 'download', required: false, type: Boolean })
  async content(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Query('download') download: string | undefined, @Res({ passthrough: true }) res: Response) {
    const { meta, referenceNo, stream } = await this.svc.open(u, id);
    const name = `${referenceNo}-valuation-report-v${meta.versionNo}${meta.isFinal ? '' : '-draft'}.pdf`;
    res.set({
      'Content-Type': 'application/pdf',
      'Content-Length': String(meta.sizeBytes),
      'Content-Disposition': `${download === 'true' ? 'attachment' : 'inline'}; filename="${name}"`,
      'Cache-Control': 'private, no-store',
      'X-Content-Type-Options': 'nosniff',
    });
    return new StreamableFile(stream);
  }
}
