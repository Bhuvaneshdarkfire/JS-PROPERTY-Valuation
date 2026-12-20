import { Body, Controller, Delete, Get, HttpCode, Param, ParseUUIDPipe, Patch, Post } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { MeasurementsService } from './measurements.service';
import { CreateMeasurementDto, UpdateMeasurementDto } from './measurement.dto';
import { AuthUser, CurrentUser } from '../common/decorators/auth.decorators';

@ApiTags('Measurements') @ApiBearerAuth()
@Controller({ path: 'cases/:caseId/measurements', version: '1' })
export class MeasurementsController {
  constructor(private readonly svc: MeasurementsService) {}

  @Get() list(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string) { return this.svc.list(u, caseId); }
  @Post() create(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string, @Body() dto: CreateMeasurementDto) { return this.svc.create(u, caseId, dto); }
  @Patch(':id') update(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string, @Param('id', ParseUUIDPipe) id: string, @Body() dto: UpdateMeasurementDto) { return this.svc.update(u, caseId, id, dto); }
  @Delete(':id') @HttpCode(204)
  async remove(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string, @Param('id', ParseUUIDPipe) id: string) { await this.svc.remove(u, caseId, id); }
}
