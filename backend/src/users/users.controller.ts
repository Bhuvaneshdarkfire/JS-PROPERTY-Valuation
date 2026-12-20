import { Body, Controller, Get, Param, ParseUUIDPipe, Patch, Post, Query } from '@nestjs/common';
import { ApiBearerAuth, ApiProperty, ApiPropertyOptional, ApiTags } from '@nestjs/swagger';
import { Transform } from 'class-transformer';
import { IsBoolean, IsEmail, IsOptional, IsString, Matches, MaxLength, MinLength } from 'class-validator';
import { UsersService } from './users.service';
import { AuthUser, CurrentUser, Roles } from '../common/decorators/auth.decorators';
import { PaginationQueryDto } from '../common/dto/pagination.dto';
import { PASSWORD_MESSAGE, PASSWORD_RULE } from '../auth/dto/auth.dto';

export class UpdateProfileDto {
  @ApiPropertyOptional() @IsOptional() @IsString() @MinLength(2) @MaxLength(120) fullName?: string;
  @ApiPropertyOptional() @IsOptional() @Matches(/^\+?[0-9 -]{7,15}$/, { message: 'phone is invalid' }) phone?: string;
}

export class CreateAdminDto {
  @ApiProperty() @Transform(({ value }) => String(value).trim().toLowerCase()) @IsEmail() @MaxLength(254) email: string;
  @ApiProperty() @IsString() @MinLength(2) @MaxLength(120) fullName: string;
  @ApiPropertyOptional() @IsOptional() @Matches(/^\+?[0-9 -]{7,15}$/) phone?: string;
  @ApiProperty() @Matches(PASSWORD_RULE, { message: PASSWORD_MESSAGE }) password: string;
}

export class SetActiveDto {
  @ApiProperty() @IsBoolean() isActive: boolean;
}

@ApiTags('Users') @ApiBearerAuth()
@Controller({ path: 'users', version: '1' })
export class UsersController {
  constructor(private readonly svc: UsersService) {}

  @Get() @Roles('ADMIN')
  list(@CurrentUser() u: AuthUser, @Query() q: PaginationQueryDto) { return this.svc.list(u, q); }

  @Post('admins') @Roles('ADMIN')
  createAdmin(@CurrentUser() u: AuthUser, @Body() dto: CreateAdminDto) { return this.svc.createAdmin(u, dto); }

  @Patch('me')
  updateMe(@CurrentUser() u: AuthUser, @Body() dto: UpdateProfileDto) { return this.svc.updateProfile(u, dto); }

  @Patch(':id/active') @Roles('ADMIN')
  setActive(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: SetActiveDto) { return this.svc.setActive(u, id, dto.isActive); }
}
