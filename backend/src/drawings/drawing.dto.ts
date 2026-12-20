import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { IsInt, IsObject, IsOptional, IsString, IsUUID, MaxLength, Min, MinLength } from 'class-validator';

export class CreateDrawingDto {
  @ApiPropertyOptional() @IsOptional() @IsUUID() clientId?: string;
  @ApiProperty({ example: 'Ground floor layout' }) @IsString() @MinLength(1) @MaxLength(100) name: string;
  @ApiProperty({ description: 'Drawing document, schemaVersion 1 (docs/drawing-format.md)' }) @IsObject() data: Record<string, unknown>;
}

export class UpdateDrawingDto {
  @ApiProperty() @IsInt() @Min(1) baseVersion: number;
  @ApiPropertyOptional() @IsOptional() @IsString() @MinLength(1) @MaxLength(100) name?: string;
  @ApiPropertyOptional() @IsOptional() @IsObject() data?: Record<string, unknown>;
}
