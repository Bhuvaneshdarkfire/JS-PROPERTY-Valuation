import { Body, Controller, Delete, Get, HttpCode, Param, ParseUUIDPipe, Patch, Post } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { DrawingsService } from './drawings.service';
import { CreateDrawingDto, UpdateDrawingDto } from './drawing.dto';
import { AuthUser, CurrentUser } from '../common/decorators/auth.decorators';

@ApiTags('Drawings') @ApiBearerAuth()
@Controller({ path: 'cases/:caseId/drawings', version: '1' })
export class DrawingsController {
  constructor(private readonly svc: DrawingsService) {}

  @Get() list(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string) { return this.svc.list(u, caseId); }
  @Get(':id') get(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string, @Param('id', ParseUUIDPipe) id: string) { return this.svc.get(u, caseId, id); }
  @Post() create(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string, @Body() dto: CreateDrawingDto) { return this.svc.create(u, caseId, dto); }
  @Patch(':id') update(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string, @Param('id', ParseUUIDPipe) id: string, @Body() dto: UpdateDrawingDto) { return this.svc.update(u, caseId, id, dto); }
  @Delete(':id') @HttpCode(204)
  async remove(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string, @Param('id', ParseUUIDPipe) id: string) { await this.svc.remove(u, caseId, id); }
}
