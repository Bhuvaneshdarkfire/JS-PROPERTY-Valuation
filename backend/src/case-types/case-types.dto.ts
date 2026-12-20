import { ApiProperty, ApiPropertyOptional, PartialType } from '@nestjs/swagger';
import { Transform } from 'class-transformer';
import { ArrayMaxSize, IsArray, IsBoolean, IsInt, IsOptional, IsString, Matches, Max, MaxLength, Min, MinLength } from 'class-validator';

const upper = ({ value }: { value: unknown }) => (typeof value === 'string' ? value.trim().toUpperCase() : value);
const trim = ({ value }: { value: unknown }) => (typeof value === 'string' ? value.trim() : value);
/** Trim, drop blanks and duplicates (case-insensitive), keep order. */
const cleanStages = ({ value }: { value: unknown }) => {
  if (!Array.isArray(value)) return value;
  const seen = new Set<string>();
  return value
    .map((v) => (typeof v === 'string' ? v.trim() : v))
    .filter((v) => typeof v !== 'string' || (v && !seen.has(v.toLowerCase()) && seen.add(v.toLowerCase())));
};

export class CreateCaseTypeDto {
  @ApiProperty({ example: 'Stage Case' }) @Transform(trim) @IsString() @MinLength(2) @MaxLength(60) name: string;
  @ApiPropertyOptional({ example: 'STAGE', description: 'Derived from the name when omitted' })
  @IsOptional() @Transform(upper) @Matches(/^[A-Z][A-Z0-9_]{1,29}$/, { message: 'code must start with a letter and contain only letters, digits and _ (2–30)' }) code?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(300) description?: string;
  @ApiPropertyOptional({ example: '#D97706' }) @IsOptional() @Matches(/^#[0-9A-Fa-f]{6}$/, { message: 'color must be #RRGGBB' }) color?: string;
  @ApiPropertyOptional() @IsOptional() @IsInt() @Min(0) @Max(999) sortOrder?: number;
  @ApiPropertyOptional() @IsOptional() @IsBoolean() isDefault?: boolean;
  @ApiPropertyOptional() @IsOptional() @IsBoolean() isActive?: boolean;
  @ApiPropertyOptional({ type: [String], example: ['Foundation', 'Plinth level', 'Roof slab', 'Completed'] })
  @IsOptional() @Transform(cleanStages) @IsArray() @ArrayMaxSize(30) @IsString({ each: true }) @MaxLength(80, { each: true }) stages?: string[];
  @ApiPropertyOptional({ description: 'Require a construction stage before submission (needs at least one stage)' }) @IsOptional() @IsBoolean() requireStage?: boolean;
}

export class UpdateCaseTypeDto extends PartialType(CreateCaseTypeDto) {}
