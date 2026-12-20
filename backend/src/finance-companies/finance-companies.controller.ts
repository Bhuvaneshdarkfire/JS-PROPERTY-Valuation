import { Body, Controller, Get, Param, ParseUUIDPipe, Patch, Post, Put, Query } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { AuthUser, CurrentUser, Roles } from '../common/decorators/auth.decorators';
import { FinanceCompaniesService } from './finance-companies.service';
import { CreateFinanceCompanyDto, FinanceCompanyQueryDto, PhotoRequirementDto, SetEngineersDto, SuggestPrefixQueryDto, UpdateFinanceCompanyDto, UpdatePhotoRequirementDto } from './dto/finance-company.dto';

@ApiTags('Finance companies') @ApiBearerAuth()
@Controller({ path: 'finance-companies', version: '1' })
@Roles('ADMIN')
export class FinanceCompaniesController {
  constructor(private readonly svc: FinanceCompaniesService) {}

  @Get() list(@CurrentUser() u: AuthUser, @Query() q: FinanceCompanyQueryDto) { return this.svc.list(u, q); }

  @Get('options') @ApiOperation({ summary: 'All companies (id, name, prefix) for dropdowns and filters' })
  options(@CurrentUser() u: AuthUser) { return this.svc.options(u); }

  @Get('suggest-prefix') @ApiOperation({ summary: 'Suggest a ticket prefix and check whether one is available' })
  suggest(@CurrentUser() u: AuthUser, @Query() q: SuggestPrefixQueryDto) { return this.svc.suggest(u, q); }

  @Post() create(@CurrentUser() u: AuthUser, @Body() dto: CreateFinanceCompanyDto) { return this.svc.create(u, dto); }
  @Get(':id') get(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string) { return this.svc.get(u, id); }
  @Patch(':id') update(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: UpdateFinanceCompanyDto) { return this.svc.update(u, id, dto); }

  @Put(':id/engineers') @ApiOperation({ summary: 'Replace the list of engineers eligible for this company' })
  setEngineers(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: SetEngineersDto) { return this.svc.setEngineers(u, id, dto.engineerIds); }

  @Get(':id/eligible-engineers') @ApiOperation({ summary: 'Eligible engineers with workload; least loaded is recommended' })
  eligible(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string) { return this.svc.eligibleEngineers(u, id); }
}

@ApiTags('Photo requirements') @ApiBearerAuth()
@Controller({ path: 'photo-requirements', version: '1' })
@Roles('ADMIN')
export class PhotoRequirementsController {
  constructor(private readonly svc: FinanceCompaniesService) {}
  @Get() list(@CurrentUser() u: AuthUser) { return this.svc.listRequirements(u); }
  @Post() create(@CurrentUser() u: AuthUser, @Body() dto: PhotoRequirementDto) { return this.svc.createRequirement(u, dto); }
  @Patch(':id') update(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: UpdatePhotoRequirementDto) { return this.svc.updateRequirement(u, id, dto); }
}
