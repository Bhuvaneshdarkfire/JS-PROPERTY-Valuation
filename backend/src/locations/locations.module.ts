import { Global, Module } from '@nestjs/common';
import { GeoController, LocationsController } from './locations.controller';
import { LocationsService } from './locations.service';
import { GeocodingService } from './geocoding.service';
import { StampService } from './stamp.service';

@Global()
@Module({ controllers: [LocationsController, GeoController], providers: [LocationsService, GeocodingService, StampService], exports: [LocationsService, GeocodingService, StampService] })
export class LocationsModule {}
