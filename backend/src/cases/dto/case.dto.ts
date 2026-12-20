import { ApiProperty, ApiPropertyOptional, OmitType, PartialType } from '@nestjs/swagger';
import { Transform, Type } from 'class-transformer';
import { ArrayMaxSize, IsArray, IsBoolean, IsDateString, IsEnum, IsIn, IsInt, IsOptional, IsString, IsUUID, Matches, MaxLength, Min, MinLength } from 'class-validator';
import { CasePriority, CaseStatus } from '../../generated/prisma/enums';
import { PaginationQueryDto } from '../../common/dto/pagination.dto';
import { TRANSITIONS, CaseAction } from '../case-status.machine';

export class CreateCaseDto {
  @ApiPropertyOptional({ description: 'Leave empty to auto-generate (DPB-YYYY-NNNNN)', example: 'DPB-2026-00001' })
  @IsOptional() @IsString() @Matches(/^[A-Za-z0-9/_-]{3,40}$/, { message: 'referenceNo may contain letters, digits, / _ - (3-40 chars)' })
  referenceNo?: string;

  @ApiProperty({ example: 'Residential plot valuation – Anna Nagar' }) @IsString() @MinLength(3) @MaxLength(200)
  title: string;

  @ApiPropertyOptional({ example: 'State Bank of India' }) @IsOptional() @IsString() @MaxLength(200)
  clientName?: string;

  @ApiPropertyOptional({ example: 'Home loan' }) @IsOptional() @IsString() @MaxLength(200)
  purpose?: string;

  @ApiPropertyOptional({ enum: CasePriority }) @IsOptional() @IsEnum(CasePriority)
  priority?: CasePriority;

  @ApiPropertyOptional({ example: '2027-01-15' }) @IsOptional() @IsDateString()
  dueDate?: string;

  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(2000)
  instructions?: string;

  @ApiPropertyOptional({ description: 'Assign immediately to this engineer' }) @IsOptional() @IsUUID()
  assignedToId?: string;

  @ApiPropertyOptional({ description: 'Finance company (client). When set, a permanent ticket ID is generated and used as the reference number.' })
  @IsOptional() @IsUUID() financeCompanyId?: string;
  @ApiPropertyOptional({ example: 'Ramesh Kumar', description: 'Loan applicant; required with financeCompanyId' }) @IsOptional() @IsString() @MinLength(2) @MaxLength(150) applicantName?: string;
  @ApiPropertyOptional({ description: "Finance company's own file / case reference" }) @IsOptional() @IsString() @MaxLength(100) financeReference?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(100) loanReference?: string;
  @ApiPropertyOptional({ description: "Case type; the organization's default type is used when omitted" }) @IsOptional() @IsUUID() caseTypeId?: string;
  @ApiPropertyOptional({ description: 'With assignedToId and financeCompanyId: link the engineer to the company first (audited)' }) @IsOptional() @IsBoolean() linkEngineer?: boolean;
  @ApiPropertyOptional({ description: 'Assign to the recommended (least-loaded eligible) engineer; ignored when assignedToId is given' })
  @IsOptional() @IsBoolean() autoAssign?: boolean;

  // Initial property information known at intake.
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(60) propertyType?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(200) addressLine1?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(200) addressLine2?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(100) locality?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(100) city?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(100) district?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(100) state?: string;
  @ApiPropertyOptional() @IsOptional() @Matches(/^\d{6}$/, { message: 'pincode must be 6 digits' }) pincode?: string;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(150) ownerName?: string;
  @ApiPropertyOptional() @IsOptional() @Matches(/^\+?[0-9 -]{7,15}$/, { message: 'ownerPhone is invalid' }) ownerPhone?: string;
}

export class UpdateCaseDto extends PartialType(OmitType(CreateCaseDto, ['autoAssign', 'linkEngineer'] as const)) {}

export class AssignCaseDto {
  @ApiProperty() @IsUUID() engineerId: string;
  @ApiPropertyOptional({ description: "Also link the engineer to the case's finance company if not linked yet (explicit admin action, audited)" }) @IsOptional() @IsBoolean() linkEngineer?: boolean;
  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(1000) comment?: string;
}

const ACTIONS = (Object.keys(TRANSITIONS) as CaseAction[]).filter((a) => a !== 'assign');

export class TransitionDto {
  @ApiProperty({ enum: ACTIONS }) @IsIn(ACTIONS)
  action: Exclude<CaseAction, 'assign'>;

  @ApiPropertyOptional() @IsOptional() @IsString() @MaxLength(2000)
  comment?: string;

  @ApiPropertyOptional({ description: 'Optimistic concurrency: the case version the client last saw' })
  @IsOptional() @Type(() => Number) @IsInt() @Min(1)
  expectedVersion?: number;
}

const toArray = ({ value }: { value: unknown }) => (value === undefined ? undefined : Array.isArray(value) ? value : String(value).split(','));

export class CaseQueryDto extends PaginationQueryDto {
  @ApiPropertyOptional({ enum: CaseStatus, isArray: true, description: 'Comma-separated statuses' })
  @IsOptional() @Transform(toArray) @IsArray() @ArrayMaxSize(10) @IsEnum(CaseStatus, { each: true })
  status?: CaseStatus[];

  @ApiPropertyOptional() @IsOptional() @IsUUID() assignedToId?: string;
  @ApiPropertyOptional({ description: 'City / locality / address contains' }) @IsOptional() @IsString() @MaxLength(100) location?: string;
  @ApiPropertyOptional({ description: 'Assigned on/after (ISO date)' }) @IsOptional() @IsDateString() assignedFrom?: string;
  @ApiPropertyOptional({ description: 'Assigned on/before (ISO date)' }) @IsOptional() @IsDateString() assignedTo?: string;
  @ApiPropertyOptional({ enum: CasePriority }) @IsOptional() @IsEnum(CasePriority) priority?: CasePriority;
  @ApiPropertyOptional({ description: "Finance company id, or 'none' for cases without one" })
  @IsOptional() @Matches(/^(none|[0-9a-f-]{36})$/i, { message: "financeCompanyId must be a UUID or 'none'" }) financeCompanyId?: string;
  @ApiPropertyOptional({ description: "Case type id, or 'none' for cases without one" })
  @IsOptional() @Matches(/^(none|[0-9a-f-]{36})$/i, { message: "caseTypeId must be a UUID or 'none'" }) caseTypeId?: string;
  @ApiPropertyOptional({ description: 'Property type equals' }) @IsOptional() @IsString() @MaxLength(60) propertyType?: string;
  @ApiPropertyOptional({ enum: ['createdAt', 'assignedAt', 'dueDate', 'updatedAt', 'referenceNo'] })
  @IsOptional() @IsIn(['createdAt', 'assignedAt', 'dueDate', 'updatedAt', 'referenceNo'])
  sort: 'createdAt' | 'assignedAt' | 'dueDate' | 'updatedAt' | 'referenceNo' = 'updatedAt';
}

export class ReviewCommentDto {
  @ApiPropertyOptional({ example: 'measurements' }) @IsOptional() @IsString() @MaxLength(60) section?: string;
  @ApiProperty() @IsString() @MinLength(1) @MaxLength(2000) comment: string;
}
