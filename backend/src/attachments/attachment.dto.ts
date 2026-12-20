import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { Transform, Type } from 'class-transformer';
import { ArrayMaxSize, ArrayMinSize, IsArray, IsDateString, IsEnum, IsIn, IsInt, IsLatitude, IsLongitude, IsNumber, IsOptional, IsString, IsUUID, Matches, Max, MaxLength, Min, ValidateIf } from 'class-validator';
import { AttachmentCategory } from '../generated/prisma/enums';
import { LocationFixFields } from '../locations/location.dto';

export const CAPTURE_SOURCES = ['CAMERA', 'GALLERY', 'DRAWING', 'UPLOAD'] as const;
const ID = /^[A-Z0-9_]{1,40}$/;
const emptyToNull = ({ value }: { value: unknown }) => (value === '' || value === 'null' ? null : value);

/** Optional photo classification fields shared by upload, edit and bulk edit. */
class PhotoTagFields {
  @ApiPropertyOptional({ example: 'FRONT_EXTERIOR', description: 'Category id from the shared catalogue (config/form-definitions → catalog.photoCategories)' })
  @IsOptional() @Transform(emptyToNull) @ValidateIf((_, v) => v !== null) @Matches(ID) photoCategory?: string | null;
  @ApiPropertyOptional({ example: 'MAIN_ENTRANCE' }) @IsOptional() @Transform(emptyToNull) @ValidateIf((_, v) => v !== null) @Matches(ID) photoSubcategory?: string | null;
  @ApiPropertyOptional({ example: 'GROUND' }) @IsOptional() @Transform(emptyToNull) @ValidateIf((_, v) => v !== null) @Matches(ID) floor?: string | null;
  @ApiPropertyOptional({ example: 'Master bedroom' }) @IsOptional() @Transform(emptyToNull) @ValidateIf((_, v) => v !== null) @IsString() @MaxLength(80) room?: string | null;
}

class UploadTagFields extends LocationFixFields {
  @ApiPropertyOptional() @IsOptional() @Transform(emptyToNull) @ValidateIf((_, v) => v !== null) @Matches(ID) photoCategory?: string | null;
  @ApiPropertyOptional() @IsOptional() @Transform(emptyToNull) @ValidateIf((_, v) => v !== null) @Matches(ID) photoSubcategory?: string | null;
  @ApiPropertyOptional() @IsOptional() @Transform(emptyToNull) @ValidateIf((_, v) => v !== null) @Matches(ID) floor?: string | null;
  @ApiPropertyOptional() @IsOptional() @Transform(emptyToNull) @ValidateIf((_, v) => v !== null) @IsString() @MaxLength(80) room?: string | null;
}

export class UploadAttachmentDto extends UploadTagFields {
  @ApiProperty({ type: 'string', format: 'binary' }) @IsOptional() file?: unknown; // populated by multer, not the body
  @ApiPropertyOptional({ enum: AttachmentCategory, description: 'Required unless photoCategory is given (then derived)' })
  @IsOptional() @IsEnum(AttachmentCategory) category?: AttachmentCategory;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(300) caption?: string;
  @ApiPropertyOptional({ description: 'Client-generated UUID; repeat uploads with the same id are ignored' }) @IsOptional() @IsUUID() clientId?: string;
  @ApiPropertyOptional() @IsOptional() @IsDateString() capturedAt?: string;
  @ApiPropertyOptional() @IsOptional() @Type(() => Number) @IsLatitude() latitude?: number;
  @ApiPropertyOptional() @IsOptional() @Type(() => Number) @IsLongitude() longitude?: number;
  @ApiPropertyOptional({ description: 'GPS accuracy in metres as reported by the device' }) @IsOptional() @Type(() => Number) @IsNumber() @Min(0) @Max(100000) gpsAccuracy?: number;
  @ApiPropertyOptional({ enum: CAPTURE_SOURCES }) @IsOptional() @IsIn(CAPTURE_SOURCES) captureSource?: (typeof CAPTURE_SOURCES)[number];
  @ApiPropertyOptional({ description: 'Size before on-device compression' }) @IsOptional() @Type(() => Number) @IsInt() @Min(0) originalSizeBytes?: number;
  @ApiPropertyOptional({ example: 'jpeg q80 max 2048px' }) @IsOptional() @IsString() @MaxLength(60) compression?: string;
  @ApiPropertyOptional() @IsOptional() @Type(() => Number) @IsInt() @Min(0) @Max(100000) sortOrder?: number;
  @ApiPropertyOptional({ description: 'For DRAWING_EXPORT: the drawing this image renders' }) @IsOptional() @IsUUID() drawingId?: string;
}

export class UpdateAttachmentDto extends PhotoTagFields {
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(300) caption?: string;
  @ApiPropertyOptional({ enum: AttachmentCategory }) @IsOptional() @IsEnum(AttachmentCategory) category?: AttachmentCategory;
  @ApiPropertyOptional() @IsOptional() @Type(() => Number) @IsInt() @Min(0) @Max(100000) sortOrder?: number;
}

export class BulkUpdateAttachmentsDto extends PhotoTagFields {
  @ApiProperty({ type: [String] }) @IsArray() @ArrayMinSize(1) @ArrayMaxSize(200) @IsUUID('all', { each: true }) ids: string[];
}

export class BulkIdsDto {
  @ApiProperty({ type: [String] }) @IsArray() @ArrayMinSize(1) @ArrayMaxSize(500) @IsUUID('all', { each: true }) ids: string[];
}
