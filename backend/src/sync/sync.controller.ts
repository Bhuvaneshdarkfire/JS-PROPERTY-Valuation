import { Body, Controller, Get, HttpCode, Post } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { SyncService } from './sync.service';
import { SyncPushDto } from './sync.dto';
import { AuthUser, CurrentUser, Roles } from '../common/decorators/auth.decorators';

@ApiTags('Offline sync') @ApiBearerAuth() @Roles('ENGINEER')
@Controller({ path: 'sync', version: '1' })
export class SyncController {
  constructor(private readonly svc: SyncService) {}

  @Get('pull') @ApiOperation({ summary: 'Download all active assigned cases with full details for offline use' })
  pull(@CurrentUser() u: AuthUser) {
    return this.svc.pull(u);
  }

  @Post('push') @HttpCode(200) @ApiOperation({ summary: 'Apply queued offline edits; returns a result per operation' })
  push(@CurrentUser() u: AuthUser, @Body() dto: SyncPushDto) {
    return this.svc.push(u, dto.operations);
  }
}
