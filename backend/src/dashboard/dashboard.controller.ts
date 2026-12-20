import { BadRequestException, Controller, Get, Query } from '@nestjs/common';
import { ApiBearerAuth, ApiQuery, ApiTags } from '@nestjs/swagger';
import { DashboardService } from './dashboard.service';
import { AuthUser, CurrentUser } from '../common/decorators/auth.decorators';

@ApiTags('Dashboard') @ApiBearerAuth()
@Controller({ path: 'dashboard', version: '1' })
export class DashboardController {
  constructor(private readonly svc: DashboardService) {}

  @Get('summary')
  @ApiQuery({ name: 'financeCompanyId', required: false, description: "Admin only: a finance company id or 'none'" })
  summary(@CurrentUser() u: AuthUser, @Query('financeCompanyId') financeCompanyId?: string) {
    if (financeCompanyId && !/^(none|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$/i.test(financeCompanyId)) throw new BadRequestException("financeCompanyId must be a UUID or 'none'");
    return u.role === 'ADMIN' ? this.svc.admin(u, financeCompanyId || undefined) : this.svc.engineer(u);
  }
}
