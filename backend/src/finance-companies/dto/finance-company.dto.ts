import { ApiProperty, ApiPropertyOptional, PartialType } from '@nestjs/swagger';
import { Transform, Type } from 'class-transformer';
import { ArrayMaxSize, IsArray, IsBoolean, IsEmail, IsEnum, IsInt, IsOptional, IsString, IsUUID, Matches, Max, MaxLength, Min, MinLength } from 'class-validator';
import { TicketFormat } from '../../generated/prisma/enums';
import { PaginationQueryDto } from '../../common/dto/pagination.dto';

const upper = ({ value }: { value: unknown }) => (typeof value === 'string' ? value.trim().toUpperCase() : value);
const bool = ({ value }: { value: unknown }) => (value === 'true' ? true : value === 'false' ? false : value);

export class CreateFinanceCompanyDto {
  @ApiProperty({ example: 'Bajaj Finance' }) @IsString() @MinLength(2) @MaxLength(150) name: string;
  @ApiProperty({ example: 'BA', description: '2–4 letters/digits, starting with a letter; unique in the organization' })
  @Transform(upper) @Matches(/^[A-Z][A-Z0-9]{1,3}$/, { message: 'ticketPrefix must be 2–4 letters or digits and start with a letter' })
  ticketPrefix: string;
  @ApiPropertyOptional({ enum: TicketFormat, description: 'NAME_SEQ = BA-RAMESH-000001 (default), SEQ_ONLY = BA-000001' })
  @IsOptional() @IsEnum(TicketFormat) ticketFormat?: TicketFormat;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(150) displayName?: string;
  @ApiPropertyOptional() @IsOptional() @Transform(upper) @Matches(/^[A-Z0-9_-]{1,20}$/, { message: 'code may contain letters, digits, _ and - (max 20)' }) code?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(150) branchName?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(150) contactPerson?: string;
  @ApiPropertyOptional() @IsOptional() @IsEmail() @MaxLength(200) email?: string;
  @ApiPropertyOptional() @IsOptional() @Matches(/^\+?[0-9 -]{7,15}$/, { message: 'phone is invalid' }) phone?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(500) address?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(2000) notes?: string;
  @ApiPropertyOptional() @IsOptional() @IsBoolean() isActive?: boolean;
}

export class UpdateFinanceCompanyDto extends PartialType(CreateFinanceCompanyDto) {}

export class FinanceCompanyQueryDto extends PaginationQueryDto {
  @ApiPropertyOptional() @IsOptional() @Transform(bool) @IsBoolean() isActive?: boolean;
}

export class SuggestPrefixQueryDto {
  @ApiProperty() @IsString() @MinLength(1) @MaxLength(150) name: string;
  @ApiPropertyOptional({ description: 'Prefix to check (defaults to the suggestion)' }) @IsOptional() @Transform(upper) @IsString() @MaxLength(4) prefix?: string;
  @ApiPropertyOptional({ description: 'Company being edited (its own prefix does not count as taken)' }) @IsOptional() @IsUUID() excludeId?: string;
}

export class SetEngineersDto {
  @ApiProperty({ type: [String] }) @IsArray() @ArrayMaxSize(500) @IsUUID('all', { each: true }) engineerIds: string[];
}

export class PhotoRequirementDto {
  @ApiPropertyOptional({ description: 'Null/omitted = all finance companies' }) @IsOptional() @IsUUID() financeCompanyId?: string | null;
  @ApiPropertyOptional({ description: 'Null/omitted = all property types' }) @IsOptional() @IsString() @MaxLength(60) propertyType?: string | null;
  @ApiProperty({ example: 'FRONT_EXTERIOR' }) @IsString() @MaxLength(40) categoryId: string;
  @ApiPropertyOptional({ default: 1 }) @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(50) minCount?: number;
  @ApiPropertyOptional() @IsOptional() @IsBoolean() isActive?: boolean;
}

export class UpdatePhotoRequirementDto {
  @ApiPropertyOptional() @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(50) minCount?: number;
  @ApiPropertyOptional() @IsOptional() @IsBoolean() isActive?: boolean;
}
