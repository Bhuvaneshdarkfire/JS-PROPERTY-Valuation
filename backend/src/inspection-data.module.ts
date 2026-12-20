import { Module } from '@nestjs/common';
import { PropertyController } from './property/property.controller';
import { PropertyService } from './property/property.service';
import { InspectionsController } from './inspections/inspections.controller';
import { InspectionsService } from './inspections/inspections.service';
import { ValuationsController } from './valuations/valuations.controller';
import { ValuationsService } from './valuations/valuations.service';
import { MeasurementsController } from './measurements/measurements.controller';
import { MeasurementsService } from './measurements/measurements.service';
import { DrawingsController } from './drawings/drawings.controller';
import { DrawingsService } from './drawings/drawings.service';
import { AttachmentsController } from './attachments/attachments.controller';
import { AttachmentsService } from './attachments/attachments.service';
import { SyncController } from './sync/sync.controller';
import { SyncService } from './sync/sync.service';
import { DashboardController } from './dashboard/dashboard.controller';
import { DashboardService } from './dashboard/dashboard.service';
import { ConfigController } from './config/config.controller';

/** Case-scoped inspection data, offline sync and dashboard statistics. */
@Module({
  controllers: [PropertyController, InspectionsController, ValuationsController, MeasurementsController, DrawingsController, AttachmentsController, SyncController, DashboardController, ConfigController],
  providers: [PropertyService, InspectionsService, ValuationsService, MeasurementsService, DrawingsService, AttachmentsService, SyncService, DashboardService],
  exports: [AttachmentsService, DrawingsService],
})
export class InspectionDataModule {}
