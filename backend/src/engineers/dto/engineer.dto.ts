import { ApiProperty, ApiPropertyOptional, OmitType, PartialType } from '@nestjs/swagger';
import { Transform } from 'class-transformer';
import { IsBoolean, IsDateString, IsEmail, IsOptional, IsString, Matches, MaxLength, MinLength } from 'class-validator';
import { PASSWORD_MESSAGE, PASSWORD_RULE } from '../../auth/dto/auth.dto';
import { PaginationQueryDto } from '../../common/dto/pagination.dto';

export class CreateEngineerDto {
  @ApiProperty() @Transform(({ value }) => String(value).trim().toLowerCase()) @IsEmail() @MaxLength(254) email: string;
  @ApiProperty() @IsString() @MinLength(2) @MaxLength(120) fullName: string;
  @ApiPropertyOptional() @IsOptional() @Matches(/^\+?[0-9 -]{7,15}$/, { message: 'phone is invalid' }) phone?: string;
  @ApiProperty({ description: 'Initial password; the engineer should change it after first login' })
  @Matches(PASSWORD_RULE, { message: PASSWORD_MESSAGE }) password: string;
  @ApiProperty({ example: 'ENG-001' }) @Matches(/^[A-Za-z0-9-]{2,30}$/) employeeCode: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(100) designation?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(150) qualification?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(60) licenseNumber?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(100) region?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(300) address?: string;
  @ApiPropertyOptional() @IsOptional() @IsDateString() joinedOn?: string;
}

export class UpdateEngineerDto extends PartialType(OmitType(CreateEngineerDto, ['password', 'email'] as const)) {
  @ApiPropertyOptional() @IsOptional() @IsBoolean() isActive?: boolean;
}

export class AdminSetPasswordDto {
  @ApiProperty() @Matches(PASSWORD_RULE, { message: PASSWORD_MESSAGE }) password: string;
}

export class EngineerQueryDto extends PaginationQueryDto {
  @ApiPropertyOptional() @IsOptional() @Transform(({ value }) => (value === undefined ? undefined : value === 'true' || value === true)) @IsBoolean()
  isActive?: boolean;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(100) region?: string;
}
