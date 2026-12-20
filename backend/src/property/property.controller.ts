import { Body, Controller, Get, Param, ParseUUIDPipe, Put } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { PropertyService } from './property.service';
import { UpsertPropertyDto } from './property.dto';
import { AuthUser, CurrentUser } from '../common/decorators/auth.decorators';

@ApiTags('Property details') @ApiBearerAuth()
@Controller({ path: 'cases/:caseId/property', version: '1' })
export class PropertyController {
  constructor(private readonly svc: PropertyService) {}

  @Get() get(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string) { return this.svc.get(u, caseId); }
  @Put() upsert(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string, @Body() dto: UpsertPropertyDto) { return this.svc.upsert(u, caseId, dto); }
}
