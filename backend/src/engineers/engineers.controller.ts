import { Body, Controller, Get, HttpCode, Param, ParseUUIDPipe, Patch, Post, Query } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { EngineersService } from './engineers.service';
import { AdminSetPasswordDto, CreateEngineerDto, EngineerQueryDto, UpdateEngineerDto } from './dto/engineer.dto';
import { AuthUser, CurrentUser, Roles } from '../common/decorators/auth.decorators';

@ApiTags('Engineers') @ApiBearerAuth() @Roles('ADMIN')
@Controller({ path: 'engineers', version: '1' })
export class EngineersController {
  constructor(private readonly svc: EngineersService) {}

  @Get() list(@CurrentUser() u: AuthUser, @Query() q: EngineerQueryDto) { return this.svc.list(u, q); }
  @Post() create(@CurrentUser() u: AuthUser, @Body() dto: CreateEngineerDto) { return this.svc.create(u, dto); }
  @Get(':id') get(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string) { return this.svc.get(u, id); }
  @Patch(':id') update(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: UpdateEngineerDto) { return this.svc.update(u, id, dto); }

  @Post(':id/password') @HttpCode(204)
  async setPassword(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: AdminSetPasswordDto) {
    await this.svc.setPassword(u, id, dto.password);
  }
}
