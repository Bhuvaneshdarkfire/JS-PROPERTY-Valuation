import { Body, Controller, Get, Param, ParseUUIDPipe, Put } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { ValuationsService } from './valuations.service';
import { UpsertValuationDto } from './valuation.dto';
import { AuthUser, CurrentUser } from '../common/decorators/auth.decorators';

@ApiTags('Valuation details') @ApiBearerAuth()
@Controller({ path: 'cases/:caseId/valuation', version: '1' })
export class ValuationsController {
  constructor(private readonly svc: ValuationsService) {}

  @Get() get(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string) { return this.svc.get(u, caseId); }
  @Put() upsert(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string, @Body() dto: UpsertValuationDto) { return this.svc.upsert(u, caseId, dto); }
}
