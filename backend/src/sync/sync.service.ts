import { HttpException, Injectable } from '@nestjs/common';
import { plainToInstance, ClassConstructor } from 'class-transformer';
import { validate } from 'class-validator';
import { PrismaService } from '../prisma/prisma.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { CasesService } from '../cases/cases.service';
import { PropertyService } from '../property/property.service';
import { InspectionsService } from '../inspections/inspections.service';
import { ValuationsService } from '../valuations/valuations.service';
import { MeasurementsService } from '../measurements/measurements.service';
import { DrawingsService } from '../drawings/drawings.service';
import { UpsertPropertyDto } from '../property/property.dto';
import { UpsertInspectionDto } from '../inspections/inspection.dto';
import { UpsertValuationDto } from '../valuations/valuation.dto';
import { CreateMeasurementDto, UpdateMeasurementDto } from '../measurements/measurement.dto';
import { CreateDrawingDto, UpdateDrawingDto } from '../drawings/drawing.dto';
import { SyncOperationDto, SyncResult } from './sync.dto';
import { CaseStatus } from '../generated/prisma/enums';

class OpValidationError extends Error {
  constructor(public details: string[]) {
    super('Validation failed');
  }
}

const PULL_STATUSES: CaseStatus[] = ['ASSIGNED', 'IN_PROGRESS', 'SUBMITTED', 'UNDER_REVIEW', 'CORRECTION_REQUIRED', 'RESUBMITTED'];

/**
 * Offline synchronization. The mobile app queues edits locally and pushes them
 * in order. Each operation is idempotent by opId; version mismatches come back
 * as per-operation conflicts (never silently overwritten).
 */
@Injectable()
export class SyncService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly cases: CasesService,
    private readonly property: PropertyService,
    private readonly inspections: InspectionsService,
    private readonly valuations: ValuationsService,
    private readonly measurements: MeasurementsService,
    private readonly drawings: DrawingsService,
  ) {}

  async push(user: AuthUser, ops: SyncOperationDto[]): Promise<{ results: SyncResult[]; serverTime: string }> {
    const results: SyncResult[] = [];
    for (const op of ops) results.push(await this.apply(user, op));
    return { results, serverTime: new Date().toISOString() };
  }

  /** Full snapshot of the engineer's active cases plus recently decided ones. */
  async pull(user: AuthUser) {
    const recent = new Date(Date.now() - 30 * 86_400_000);
    const rows = await this.prisma.case.findMany({
      where: {
        organizationId: user.organizationId,
        assignedToId: user.id,
        OR: [{ status: { in: PULL_STATUSES } }, { status: { in: ['APPROVED', 'REJECTED'] }, updatedAt: { gte: recent } }],
      },
      select: { id: true },
      orderBy: { updatedAt: 'desc' },
      take: 200,
    });
    const cases = [];
    for (const r of rows) cases.push(await this.cases.get(user, r.id));
    return { serverTime: new Date().toISOString(), activeCaseIds: rows.map((r) => r.id), cases };
  }

  private async apply(user: AuthUser, op: SyncOperationDto): Promise<SyncResult> {
    const prior = await this.prisma.syncOperation.findUnique({ where: { id: op.opId } });
    if (prior) {
      if (prior.userId !== user.id) return { opId: op.opId, status: 'error', code: 'OP_ID_REUSED', message: 'opId belongs to another user' };
      return { ...(prior.result as object), opId: op.opId, status: 'duplicate' } as SyncResult;
    }
    try {
      const record = (await this.dispatch(user, op)) as { id?: string; version?: number } | undefined;
      const result: SyncResult = { opId: op.opId, status: 'applied', entityId: record?.id ?? op.entityId, version: record?.version, record };
      await this.prisma.syncOperation.create({
        data: { id: op.opId, userId: user.id, entity: op.entity, entityId: result.entityId ?? null, result: { entityId: result.entityId, version: result.version } as object },
      });
      return result;
    } catch (err) {
      if (err instanceof OpValidationError) return { opId: op.opId, status: 'error', code: 'VALIDATION_ERROR', message: err.message, details: err.details };
      if (err instanceof HttpException) {
        const body = err.getResponse() as any;
        if (body?.code === 'VERSION_CONFLICT') return { opId: op.opId, status: 'conflict', server: body.details?.server ?? null };
        return { opId: op.opId, status: 'error', code: body?.code ?? 'ERROR', message: body?.message ?? err.message, details: body?.details };
      }
      throw err;
    }
  }

  private async dispatch(user: AuthUser, op: SyncOperationDto) {
    const d = op.data ?? {};
    const need = () => {
      if (!op.entityId) throw new OpValidationError(['entityId is required for update/delete']);
      return op.entityId;
    };
    switch (`${op.entity}:${op.action}`) {
      case 'property:upsert':
        return this.property.upsert(user, op.caseId, await dto(UpsertPropertyDto, d));
      case 'inspection:upsert':
        return this.inspections.upsert(user, op.caseId, await dto(UpsertInspectionDto, d));
      case 'valuation:upsert':
        return this.valuations.upsert(user, op.caseId, await dto(UpsertValuationDto, d));
      case 'measurement:create':
        return this.measurements.create(user, op.caseId, await dto(CreateMeasurementDto, d));
      case 'measurement:update':
        return this.measurements.update(user, op.caseId, need(), await dto(UpdateMeasurementDto, d));
      case 'measurement:delete':
        return this.measurements.remove(user, op.caseId, need());
      case 'drawing:create':
        return this.drawings.create(user, op.caseId, await dto(CreateDrawingDto, d));
      case 'drawing:update':
        return this.drawings.update(user, op.caseId, need(), await dto(UpdateDrawingDto, d));
      case 'drawing:delete':
        return this.drawings.remove(user, op.caseId, need());
      default:
        throw new OpValidationError([`Unsupported operation ${op.entity}:${op.action}`]);
    }
  }
}

async function dto<T extends object>(cls: ClassConstructor<T>, plain: object): Promise<T> {
  const inst = plainToInstance(cls, plain);
  const errors = await validate(inst, { whitelist: true, forbidNonWhitelisted: true });
  if (errors.length) throw new OpValidationError(errors.flatMap((e) => Object.values(e.constraints ?? { [e.property]: `${e.property} is invalid` })));
  return inst;
}
