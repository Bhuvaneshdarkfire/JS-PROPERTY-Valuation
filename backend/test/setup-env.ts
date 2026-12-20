import 'dotenv/config';
import * as path from 'path';
import { mkdtempSync } from 'fs';
import { tmpdir } from 'os';

/** Points the app at the per-run e2e database and a throwaway upload directory. */
if (!process.env.E2E_DATABASE_URL) throw new Error('E2E_DATABASE_URL not set (global-setup did not run)');
process.env.DATABASE_URL = process.env.E2E_DATABASE_URL;
process.env.NODE_ENV = 'test';
process.env.SMTP_HOST = '';
process.env.UPLOAD_DIR = mkdtempSync(path.join(tmpdir(), 'dpb-e2e-uploads-'));
// Never call real map tile or geocoding services from tests, whatever the local .env configures.
for (const k of ['GEOCODER_URL', 'MAP_TILE_URL', 'MAP_SATELLITE_URL', 'MAP_LABELS_URL', 'MAP_ALLOW_EMBED']) process.env[k] = '';
