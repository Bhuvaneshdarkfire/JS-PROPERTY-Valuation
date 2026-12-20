import { Controller, Get } from '@nestjs/common';
import { ApiBearerAuth, ApiTags } from '@nestjs/swagger';
import { FORM_DEFINITIONS } from './form-definitions';
import { CATALOG } from '../catalog/catalog';
import { GeocodingService } from '../locations/geocoding.service';
import { locationRules, mapsConfig } from '../locations/maps-config';
import { MAX_UPLOAD_BYTES_DEFAULT, ALLOWED_UPLOAD_MIME } from '../attachments/file-validation';

@ApiTags('Config') @ApiBearerAuth()
@Controller({ path: 'config', version: '1' })
export class ConfigController {
  constructor(private readonly geocoder: GeocodingService) {}

  @Get('form-definitions')
  formDefinitions() {
    return { ...FORM_DEFINITIONS, catalog: CATALOG, maps: mapsConfig(this.geocoder.configured), location: locationRules(), upload: { maxBytes: Number(process.env.MAX_UPLOAD_MB ?? 0) * 1024 * 1024 || MAX_UPLOAD_BYTES_DEFAULT, mimeTypes: ALLOWED_UPLOAD_MIME } };
  }
}
