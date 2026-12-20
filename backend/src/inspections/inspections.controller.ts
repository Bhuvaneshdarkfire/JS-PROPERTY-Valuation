import { Body, Controller, Get, Param, ParseUUIDPipe, Put } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { InspectionsService } from './inspections.service';
import { UpsertInspectionDto } from './inspection.dto';
import { AuthUser, CurrentUser } from '../common/decorators/auth.decorators';

@ApiTags('Inspections') @ApiBearerAuth()
@Controller({ path: 'cases/:caseId/inspection', version: '1' })
export class InspectionsController {
  constructor(private readonly svc: InspectionsService) {}

  @Get() get(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string) { return this.svc.get(u, caseId); }
  @Put() upsert(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string, @Body() dto: UpsertInspectionDto) { return this.svc.upsert(u, caseId, dto); }
}
