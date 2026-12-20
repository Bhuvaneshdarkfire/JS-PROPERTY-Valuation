import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import { ArrayMaxSize, ArrayMinSize, IsArray, IsIn, IsObject, IsOptional, IsUUID, ValidateNested } from 'class-validator';

export const SYNC_ENTITIES = ['property', 'inspection', 'valuation', 'measurement', 'drawing'] as const;
export const SYNC_ACTIONS = ['upsert', 'create', 'update', 'delete'] as const;

export class SyncOperationDto {
  @ApiProperty({ description: 'Client-generated UUID; replays return the original result' }) @IsUUID() opId: string;
  @ApiProperty({ enum: SYNC_ENTITIES }) @IsIn(SYNC_ENTITIES) entity: (typeof SYNC_ENTITIES)[number];
  @ApiProperty({ enum: SYNC_ACTIONS }) @IsIn(SYNC_ACTIONS) action: (typeof SYNC_ACTIONS)[number];
  @ApiProperty() @IsUUID() caseId: string;
  @ApiPropertyOptional({ description: 'Server id for update/delete of measurements and drawings' }) @IsOptional() @IsUUID() entityId?: string;
  @ApiPropertyOptional({ description: 'Payload matching the entity endpoint DTO (including baseVersion)' }) @IsOptional() @IsObject() data?: Record<string, unknown>;
}

export class SyncPushDto {
  @ApiProperty({ type: [SyncOperationDto] })
  @IsArray() @ArrayMinSize(1) @ArrayMaxSize(200) @ValidateNested({ each: true }) @Type(() => SyncOperationDto)
  operations: SyncOperationDto[];
}

export type SyncResult =
  | { opId: string; status: 'applied' | 'duplicate'; entityId?: string; version?: number; record?: unknown }
  | { opId: string; status: 'conflict'; server: unknown }
  | { opId: string; status: 'error'; code: string; message: string; details?: unknown };
