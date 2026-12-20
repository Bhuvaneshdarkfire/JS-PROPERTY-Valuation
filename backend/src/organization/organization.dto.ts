import { ApiPropertyOptional } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import { IsEmail, IsOptional, IsString, IsUrl, IsUUID, Matches, MaxLength, ValidateNested } from 'class-validator';
import { PaginationQueryDto } from '../common/dto/pagination.dto';

export class OrganizationSettingsDto {
  @ApiPropertyOptional({ description: 'Printed at the end of every report' }) @IsOptional() @IsString() @MaxLength(3000) reportDisclaimer?: string;
}

export class UpdateOrganizationDto {
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(200) name?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(500) address?: string;
  @ApiPropertyOptional() @IsOptional() @Matches(/^\+?[0-9 -]{7,20}$/, { message: 'phone is invalid' }) phone?: string;
  @ApiPropertyOptional() @IsOptional() @IsEmail() @MaxLength(254) email?: string;
  @ApiPropertyOptional() @IsOptional() @IsUrl({ require_protocol: true, protocols: ['https', 'http'] }) @MaxLength(200) website?: string;
  @ApiPropertyOptional({ type: OrganizationSettingsDto }) @IsOptional() @ValidateNested() @Type(() => OrganizationSettingsDto) settings?: OrganizationSettingsDto;
}

export class AuditQueryDto extends PaginationQueryDto {
  @ApiPropertyOptional() @IsOptional() @IsUUID() userId?: string;
  @ApiPropertyOptional({ description: 'Entity type, e.g. case, user, report_version' }) @IsOptional() @IsString() @MaxLength(40) entity?: string;
  @ApiPropertyOptional() @IsOptional() @IsUUID() entityId?: string;
  @ApiPropertyOptional({ description: 'Action prefix, e.g. case.status' }) @IsOptional() @IsString() @MaxLength(60) action?: string;
}

