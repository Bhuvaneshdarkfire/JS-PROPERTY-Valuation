import { ApiPropertyOptional } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import { ArrayMaxSize, IsArray, IsDateString, IsEnum, IsIn, IsInt, IsLatitude, IsLongitude, IsNumber, IsOptional, IsString, Max, MaxLength, Min, ValidateNested } from 'class-validator';
import { VersionedDto } from '../common/dto/versioned.dto';
import { FORM_DEFINITIONS as F } from '../config/form-definitions';
import { IsJsonObject } from '../common/utils/validators';
import { AreaUnit, LengthUnit } from '../generated/prisma/enums';

export class FloorDetailDto {
  @ApiPropertyOptional({ enum: F.floorNames }) @IsIn(F.floorNames) floor: string;
  @ApiPropertyOptional({ enum: F.floorUses }) @IsOptional() @IsIn(F.floorUses) use?: string;
  @ApiPropertyOptional() @IsOptional() @IsNumber({ maxDecimalPlaces: 3 }) @Min(0) @Max(1e7) area?: number;
  @ApiPropertyOptional({ enum: AreaUnit }) @IsOptional() @IsEnum(AreaUnit) areaUnit?: AreaUnit;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(60) construction?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(300) remarks?: string;
}

export class UpsertInspectionDto extends VersionedDto {
  @ApiPropertyOptional() @IsOptional() @IsDateString() inspectedAt?: string;
  @ApiPropertyOptional() @IsOptional() @IsLatitude() siteLatitude?: number;
  @ApiPropertyOptional() @IsOptional() @IsLongitude() siteLongitude?: number;
  @ApiPropertyOptional({ enum: F.constructionTypes }) @IsOptional() @IsIn(F.constructionTypes) constructionType?: string;
  @ApiPropertyOptional({ enum: F.buildingConditions }) @IsOptional() @IsIn(F.buildingConditions) buildingCondition?: string;
  @ApiPropertyOptional() @IsOptional() @IsInt() @Min(0) @Max(300) buildingAgeYears?: number;
  @ApiPropertyOptional() @IsOptional() @IsInt() @Min(0) @Max(200) numberOfFloors?: number;
  @ApiPropertyOptional({ type: [FloorDetailDto] }) @IsOptional() @IsArray() @ArrayMaxSize(60) @ValidateNested({ each: true }) @Type(() => FloorDetailDto) floorDetails?: FloorDetailDto[];
  @ApiPropertyOptional({ enum: F.roadAccessTypes }) @IsOptional() @IsIn(F.roadAccessTypes) roadAccess?: string;
  @ApiPropertyOptional() @IsOptional() @IsNumber({ maxDecimalPlaces: 2 }) @Min(0) @Max(1000) roadWidth?: number;
  @ApiPropertyOptional({ enum: LengthUnit }) @IsOptional() @IsEnum(LengthUnit) roadWidthUnit?: LengthUnit;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(2000) surroundings?: string;
  @ApiPropertyOptional({ enum: F.amenities, isArray: true }) @IsOptional() @IsArray() @ArrayMaxSize(30) @IsIn(F.amenities, { each: true }) amenities?: string[];
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(5000) observations?: string;
  @ApiPropertyOptional({ description: "Construction stage reached; must be one of the case type's stages" }) @IsOptional() @IsString() @MaxLength(80) constructionStage?: string | null;
  @ApiPropertyOptional({ description: 'Stage completion estimated by the engineer, 0–100 %' }) @IsOptional() @IsInt() @Min(0) @Max(100) stageProgress?: number | null;
  @ApiPropertyOptional() @IsOptional() @IsJsonObject() extra?: Record<string, unknown>;
  @ApiPropertyOptional() @IsOptional() @IsDateString() clientUpdatedAt?: string;
}
