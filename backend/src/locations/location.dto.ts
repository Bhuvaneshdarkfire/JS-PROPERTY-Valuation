import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { Transform, Type } from 'class-transformer';
import { IsBoolean, IsDateString, IsIn, IsLatitude, IsLongitude, IsNumber, IsObject, IsOptional, IsString, IsUUID, Max, MaxLength, Min } from 'class-validator';
import { Address, cleanAddress } from './address';

export const LOCATION_SOURCES = ['GPS', 'NETWORK', 'FUSED', 'EXIF', 'OCR', 'MAP', 'ADMIN'] as const;
const toAddress = ({ value }: { value: unknown }) => {
  if (typeof value === 'string') {
    try { return cleanAddress(JSON.parse(value)); } catch { return null; }
  }
  return cleanAddress(value);
};
const toBool = ({ value }: { value: unknown }) => (value === 'true' ? true : value === 'false' ? false : value);

/** Fields describing one fix. Shared by the location API and the photo upload form. */
export class LocationFixFields {
  @ApiPropertyOptional() @IsOptional() @Type(() => Number) @IsNumber() @Min(0) @Max(100000) accuracyM?: number;
  @ApiPropertyOptional() @IsOptional() @Type(() => Number) @IsNumber() @Min(-1000) @Max(10000) altitudeM?: number;
  @ApiPropertyOptional({ description: 'Compass heading, degrees from north' }) @IsOptional() @Type(() => Number) @IsNumber() @Min(0) @Max(360) headingDeg?: number;
  @ApiPropertyOptional({ description: 'Time of the GPS fix' }) @IsOptional() @IsDateString() locationAt?: string;
  @ApiPropertyOptional({ enum: LOCATION_SOURCES }) @IsOptional() @IsIn(LOCATION_SOURCES) locationSource?: (typeof LOCATION_SOURCES)[number];
  @ApiPropertyOptional({ description: 'Android mock-location flag, if reported' }) @IsOptional() @Transform(toBool) @IsBoolean() isMock?: boolean;
  @ApiPropertyOptional({ description: 'Address detected by the configured geocoder (JSON object)' }) @IsOptional() @Transform(toAddress) @IsObject() detectedAddress?: Address | null;
  @ApiPropertyOptional({ description: 'When the detected address was looked up' }) @IsOptional() @IsDateString() geocodedAt?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(120) geocoder?: string;
}

export class CreateLocationDto extends LocationFixFields {
  @ApiProperty({ enum: ['ENGINEER_CONFIRMED', 'MANUAL_CORRECTION', 'IMPORTED_OCR'] }) @IsIn(['ENGINEER_CONFIRMED', 'MANUAL_CORRECTION', 'IMPORTED_OCR']) type: 'ENGINEER_CONFIRMED' | 'MANUAL_CORRECTION' | 'IMPORTED_OCR';
  @ApiProperty() @Type(() => Number) @IsLatitude() latitude: number;
  @ApiProperty() @Type(() => Number) @IsLongitude() longitude: number;
  @ApiPropertyOptional() @IsOptional() @IsUUID() clientId?: string;
  @ApiPropertyOptional({ description: 'Record being corrected (MANUAL_CORRECTION) or the photo whose text was read (IMPORTED_OCR → attachmentId)' }) @IsOptional() @IsUUID() correctsId?: string;
  @ApiPropertyOptional() @IsOptional() @IsUUID() attachmentId?: string;
  @ApiPropertyOptional() @IsOptional() @IsDateString() capturedAt?: string;
  @ApiPropertyOptional() @IsOptional() @Transform(toAddress) @IsObject() confirmedAddress?: Address | null;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(1000) engineerRemarks?: string;
}

export class UpdateAddressDto {
  @ApiProperty({ description: 'Engineer-confirmed address; coordinates are not changed' }) @Transform(toAddress) @IsObject() confirmedAddress: Address;
  @ApiProperty({ enum: ['CONFIRMED', 'CORRECTED'] }) @IsIn(['CONFIRMED', 'CORRECTED']) addressState: 'CONFIRMED' | 'CORRECTED';
}

export class DetectedAddressDto {
  @ApiPropertyOptional() @IsOptional() @Transform(toAddress) @IsObject() detectedAddress?: Address | null;
  @ApiProperty({ enum: ['DETECTED', 'UNAVAILABLE'] }) @IsIn(['DETECTED', 'UNAVAILABLE']) addressState: 'DETECTED' | 'UNAVAILABLE';
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(120) geocoder?: string;
  @ApiPropertyOptional() @IsOptional() @IsDateString() geocodedAt?: string;
}

export class ExplanationDto {
  @ApiProperty() @IsString() @MaxLength(1000) engineerRemarks: string;
}

export class ReviewLocationDto {
  @ApiProperty({ enum: ['ACCEPTED', 'REJECTED'] }) @IsIn(['ACCEPTED', 'REJECTED']) decision: 'ACCEPTED' | 'REJECTED';
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(1000) note?: string;
}

export class ReverseGeocodeDto {
  @ApiProperty() @Type(() => Number) @IsLatitude() latitude: number;
  @ApiProperty() @Type(() => Number) @IsLongitude() longitude: number;
}
