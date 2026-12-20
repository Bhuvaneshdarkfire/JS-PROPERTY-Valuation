import { ApiProperty, ApiPropertyOptional, OmitType, PartialType } from '@nestjs/swagger';
import { IsEnum, IsInt, IsNumber, IsOptional, IsString, IsUUID, Max, MaxLength, Min, MinLength } from 'class-validator';
import { AreaUnit, LengthUnit, MeasurementCategory } from '../generated/prisma/enums';

const dim = () => (t: object, k: string) => {
  IsOptional()(t, k);
  IsNumber({ maxDecimalPlaces: 3 })(t, k);
  Min(0.001)(t, k);
  Max(1e5)(t, k);
};

export class CreateMeasurementDto {
  @ApiPropertyOptional({ description: 'Client-generated UUID for idempotent offline creation' }) @IsOptional() @IsUUID() clientId?: string;
  @ApiProperty({ enum: MeasurementCategory }) @IsEnum(MeasurementCategory) category: MeasurementCategory;
  @ApiProperty({ example: 'Plot – front' }) @IsString() @MinLength(1) @MaxLength(100) label: string;
  @ApiPropertyOptional() @dim() length?: number;
  @ApiPropertyOptional() @dim() width?: number;
  @ApiPropertyOptional() @dim() height?: number;
  @ApiPropertyOptional({ enum: LengthUnit, default: 'FT' }) @IsOptional() @IsEnum(LengthUnit) lengthUnit?: LengthUnit;
  @ApiPropertyOptional({ description: 'Measured area. If omitted and length & width are given, area = length × width.' })
  @IsOptional() @IsNumber({ maxDecimalPlaces: 3 }) @Min(0.001) @Max(1e9) area?: number;
  @ApiPropertyOptional({ enum: AreaUnit, default: 'SQFT' }) @IsOptional() @IsEnum(AreaUnit) areaUnit?: AreaUnit;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(40) floor?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(500) remarks?: string;
  @ApiPropertyOptional() @IsOptional() @IsInt() @Min(0) @Max(10000) sortOrder?: number;
}

export class UpdateMeasurementDto extends PartialType(OmitType(CreateMeasurementDto, ['clientId'] as const)) {
  @ApiProperty() @IsInt() @Min(1) baseVersion: number;
}
