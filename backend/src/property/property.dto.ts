import { ApiPropertyOptional } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import { ArrayMaxSize, IsArray, IsDateString, IsEmail, IsIn, IsLatitude, IsLongitude, IsOptional, IsString, Matches, MaxLength, ValidateNested } from 'class-validator';
import { VersionedDto } from '../common/dto/versioned.dto';
import { FORM_DEFINITIONS as F } from '../config/form-definitions';
import { IsJsonObject } from '../common/utils/validators';

export class DocumentRefDto {
  @ApiPropertyOptional({ enum: F.documentTypes }) @IsIn(F.documentTypes) type: string;
  @ApiPropertyOptional() @IsString() @MaxLength(80) number: string;
  @ApiPropertyOptional() @IsOptional() @IsDateString() date?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(150) issuedBy?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(300) remarks?: string;
}

export class UpsertPropertyDto extends VersionedDto {
  @ApiPropertyOptional({ enum: F.propertyTypes }) @IsOptional() @IsIn(F.propertyTypes) propertyType?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(200) addressLine1?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(200) addressLine2?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(100) locality?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(100) city?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(100) district?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(100) state?: string;
  @ApiPropertyOptional() @IsOptional() @Matches(/^\d{6}$/, { message: 'pincode must be 6 digits' }) pincode?: string;
  @ApiPropertyOptional() @IsOptional() @IsLatitude() latitude?: number;
  @ApiPropertyOptional() @IsOptional() @IsLongitude() longitude?: number;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(100) surveyNumber?: string;
  @ApiPropertyOptional({ type: [DocumentRefDto] }) @IsOptional() @IsArray() @ArrayMaxSize(30) @ValidateNested({ each: true }) @Type(() => DocumentRefDto) documentRefs?: DocumentRefDto[];
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(150) ownerName?: string;
  @ApiPropertyOptional() @IsOptional() @Matches(/^\+?[0-9 -]{7,15}$/, { message: 'ownerPhone is invalid' }) ownerPhone?: string;
  @ApiPropertyOptional() @IsOptional() @IsEmail() @MaxLength(254) ownerEmail?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(300) ownerAddress?: string;
  @ApiPropertyOptional({ enum: F.ownershipTypes }) @IsOptional() @IsIn(F.ownershipTypes) ownershipType?: string;
  @ApiPropertyOptional({ description: 'Additional client-specific fields' }) @IsOptional() @IsJsonObject() extra?: Record<string, unknown>;
  @ApiPropertyOptional() @IsOptional() @IsDateString() clientUpdatedAt?: string;
}
