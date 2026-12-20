import { Body, Controller, Delete, Get, HttpCode, Param, ParseUUIDPipe, Patch, Post, Query, Res, StreamableFile, UploadedFile, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { ApiBearerAuth, ApiConsumes, ApiQuery, ApiTags } from '@nestjs/swagger';
import type { Response } from 'express';
import { memoryStorage } from 'multer';
import { AttachmentsService } from './attachments.service';
import { BulkIdsDto, BulkUpdateAttachmentsDto, UpdateAttachmentDto, UploadAttachmentDto } from './attachment.dto';
import { AuthUser, CurrentUser } from '../common/decorators/auth.decorators';
import { maxUploadBytes } from './file-validation';

@ApiTags('Attachments') @ApiBearerAuth()
@Controller({ version: '1' })
export class AttachmentsController {
  constructor(private readonly svc: AttachmentsService) {}

  @Get('cases/:caseId/attachments')
  list(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string) {
    return this.svc.list(u, caseId);
  }

  @Post('cases/:caseId/attachments')
  @ApiConsumes('multipart/form-data')
  @UseInterceptors(FileInterceptor('file', { storage: memoryStorage(), limits: { fileSize: maxUploadBytes(), files: 1, fields: 30 } }))
  upload(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string, @UploadedFile() file: Express.Multer.File, @Body() dto: UploadAttachmentDto) {
    return this.svc.upload(u, caseId, file, dto);
  }

  @Patch('cases/:caseId/attachments/bulk')
  bulkUpdate(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string, @Body() dto: BulkUpdateAttachmentsDto) {
    return this.svc.bulkUpdate(u, caseId, dto);
  }

  @Post('cases/:caseId/attachments/bulk-delete') @HttpCode(200)
  bulkRemove(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string, @Body() dto: BulkIdsDto) {
    return this.svc.bulkRemove(u, caseId, dto.ids);
  }

  @Post('cases/:caseId/attachments/reorder') @HttpCode(200)
  reorder(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string, @Body() dto: BulkIdsDto) {
    return this.svc.reorder(u, caseId, dto.ids);
  }

  @Patch('attachments/:id')
  update(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: UpdateAttachmentDto) {
    return this.svc.update(u, id, dto);
  }

  @Delete('attachments/:id') @HttpCode(204)
  async remove(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    await this.svc.remove(u, id);
  }

  @Get('attachments/:id/content')
  @ApiQuery({ name: 'download', required: false, type: Boolean })
  async content(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Query('download') download: string | undefined, @Res({ passthrough: true }) res: Response) {
    const { meta, stream } = await this.svc.open(u, id);
    res.set({
      'Content-Type': meta.mimeType,
      'Content-Length': String(meta.sizeBytes),
      'Content-Disposition': `${download === 'true' ? 'attachment' : 'inline'}; filename*=UTF-8''${encodeURIComponent(meta.originalName)}`,
      'Cache-Control': 'private, max-age=300',
      'X-Content-Type-Options': 'nosniff',
      'Content-Security-Policy': "default-src 'none'; sandbox",
    });
    return new StreamableFile(stream);
  }
}
