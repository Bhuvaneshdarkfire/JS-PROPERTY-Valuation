import { ApiProperty } from '@nestjs/swagger';
import { IsInt, Min } from 'class-validator';

export class VersionedDto {
  @ApiProperty({ description: 'Version the client edited (0 when creating). A mismatch returns 409 VERSION_CONFLICT.', example: 1 })
  @IsInt() @Min(0)
  baseVersion: number;
}
