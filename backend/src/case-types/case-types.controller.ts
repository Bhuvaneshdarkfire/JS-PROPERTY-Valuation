import { Body, Controller, Delete, Get, Param, ParseUUIDPipe, Patch, Post, Query } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiQuery, ApiTags } from '@nestjs/swagger';
import { AuthUser, CurrentUser, Roles } from '../common/decorators/auth.decorators';
import { CaseTypesService } from './case-types.service';
import { CreateCaseTypeDto, UpdateCaseTypeDto } from './case-types.dto';

@ApiTags('Case types') @ApiBearerAuth()
@Controller({ path: 'case-types', version: '1' })
@Roles('ADMIN')
export class CaseTypesController {
  constructor(private readonly svc: CaseTypesService) {}

  @Get() @ApiOperation({ summary: 'Case types with case counts, in display order' }) @ApiQuery({ name: 'active', required: false })
  list(@CurrentUser() u: AuthUser, @Query('active') active?: string) { return this.svc.list(u, active === 'true'); }
  @Post() create(@CurrentUser() u: AuthUser, @Body() dto: CreateCaseTypeDto) { return this.svc.create(u, dto); }
  @Get(':id') get(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string) { return this.svc.get(u, id); }
  @Patch(':id') update(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: UpdateCaseTypeDto) { return this.svc.update(u, id, dto); }
  @Delete(':id') @ApiOperation({ summary: 'Delete an unused case type (used types must be deactivated)' })
  remove(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string) { return this.svc.remove(u, id); }
}
