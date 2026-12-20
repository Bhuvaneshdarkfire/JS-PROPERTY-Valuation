import { ApiPropertyOptional } from '@nestjs/swagger';
import { IsEnum, IsNumber, IsOptional, IsString, Max, MaxLength, Min } from 'class-validator';
import { VersionedDto } from '../common/dto/versioned.dto';
import { IsJsonObject } from '../common/utils/validators';
import { AreaUnit } from '../generated/prisma/enums';

const money = () => (target: object, key: string) => {
  IsOptional()(target, key);
  IsNumber({ maxDecimalPlaces: 2 })(target, key);
  Min(0)(target, key);
  Max(1e13)(target, key);
};

/** All figures are entered by the engineer; the platform never generates valuation numbers. */
export class UpsertValuationDto extends VersionedDto {
  @ApiPropertyOptional() @IsOptional() @IsNumber({ maxDecimalPlaces: 3 }) @Min(0) @Max(1e9) landArea?: number;
  @ApiPropertyOptional({ enum: AreaUnit }) @IsOptional() @IsEnum(AreaUnit) landAreaUnit?: AreaUnit;
  @ApiPropertyOptional() @money() landRate?: number;
  @ApiPropertyOptional() @money() landValue?: number;
  @ApiPropertyOptional() @IsOptional() @IsNumber({ maxDecimalPlaces: 3 }) @Min(0) @Max(1e9) buildingArea?: number;
  @ApiPropertyOptional({ enum: AreaUnit }) @IsOptional() @IsEnum(AreaUnit) buildingAreaUnit?: AreaUnit;
  @ApiPropertyOptional() @money() buildingRate?: number;
  @ApiPropertyOptional() @IsOptional() @IsNumber({ maxDecimalPlaces: 2 }) @Min(0) @Max(100) depreciationPct?: number;
  @ApiPropertyOptional() @money() buildingValue?: number;
  @ApiPropertyOptional() @money() marketValue?: number;
  @ApiPropertyOptional() @money() guidelineValue?: number;
  @ApiPropertyOptional() @money() realizableValue?: number;
  @ApiPropertyOptional() @money() distressValue?: number;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(5000) remarks?: string;
  @ApiPropertyOptional() @IsOptional() @IsJsonObject() extra?: Record<string, unknown>;
}
