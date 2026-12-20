import { Body, Controller, Get, Param, ParseUUIDPipe, Patch, Post, Res, StreamableFile } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import type { Response } from 'express';
import { AuthUser, CurrentUser, Roles } from '../common/decorators/auth.decorators';
import { LocationsService } from './locations.service';
import { GeocodingService } from './geocoding.service';
import { StampService } from './stamp.service';
import { CreateLocationDto, DetectedAddressDto, ExplanationDto, ReverseGeocodeDto, ReviewLocationDto, UpdateAddressDto } from './location.dto';

@ApiTags('Locations') @ApiBearerAuth()
@Controller({ version: '1' })
export class LocationsController {
  constructor(private readonly svc: LocationsService, private readonly stamps: StampService) {}

  @Get('cases/:caseId/locations')
  @ApiOperation({ summary: 'Assigned point, confirmed/corrected locations and every photo location, with verification' })
  list(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string) {
    return this.svc.list(u, caseId);
  }

  @Post('cases/:caseId/locations')
  @ApiOperation({ summary: 'Engineer-confirmed location, manual map correction or OCR-read coordinates (idempotent by clientId)' })
  create(@CurrentUser() u: AuthUser, @Param('caseId', ParseUUIDPipe) caseId: string, @Body() dto: CreateLocationDto) {
    return this.svc.create(u, caseId, dto);
  }

  @Patch('locations/:id/address')
  updateAddress(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: UpdateAddressDto) {
    return this.svc.updateAddress(u, id, dto);
  }

  @Patch('locations/:id/detected-address')
  detected(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: DetectedAddressDto) {
    return this.svc.setDetectedAddress(u, id, dto);
  }

  @Patch('locations/:id/explanation')
  explain(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: ExplanationDto) {
    return this.svc.explain(u, id, dto.engineerRemarks);
  }

  @Patch('locations/:id/review') @Roles('ADMIN')
  review(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: ReviewLocationDto) {
    return this.svc.review(u, id, dto);
  }

  @Get('attachments/:id/stamped')
  @ApiOperation({ summary: 'GPS-stamped JPEG generated on demand from the original and its stored location record' })
  async stamped(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Res({ passthrough: true }) res: Response) {
    const out = await this.stamps.render(u, id);
    res.set({ 'Content-Type': 'image/jpeg', 'Content-Length': String(out.length), 'Cache-Control': 'private, max-age=300', 'X-Content-Type-Options': 'nosniff', 'Content-Security-Policy': "default-src 'none'; sandbox", 'Content-Disposition': `inline; filename="stamped-${id}.jpg"` });
    return new StreamableFile(out);
  }

  @Get('attachments/:id/thumbnail')
  @ApiOperation({ summary: 'Cached 400px JPEG thumbnail of a photo' })
  async thumbnail(@CurrentUser() u: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Res({ passthrough: true }) res: Response) {
    const out = await this.stamps.thumbnail(u, id);
    res.set({ 'Content-Type': 'image/jpeg', 'Content-Length': String(out.length), 'Cache-Control': 'private, max-age=86400', 'X-Content-Type-Options': 'nosniff' });
    return new StreamableFile(out);
  }
}

@ApiTags('Geo') @ApiBearerAuth()
@Controller({ path: 'geo', version: '1' })
export class GeoController {
  constructor(private readonly geocoder: GeocodingService) {}

  @Post('reverse')
  @Throttle({ default: { limit: 60, ttl: 60_000 } })
  @ApiOperation({ summary: 'Reverse geocode through the configured provider. Only the coordinates are sent to the provider.' })
  reverse(@Body() dto: ReverseGeocodeDto) {
    return this.geocoder.reverse(dto.latitude, dto.longitude);
  }
}
