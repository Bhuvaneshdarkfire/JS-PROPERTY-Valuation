/**
 * Writes the shared catalogue to the mobile app's bundled copy.
 * Run from backend/: npm run catalog:export
 */
import { mkdirSync, writeFileSync } from 'fs';
import { dirname, resolve } from 'path';
import { CATALOG } from '../catalog/catalog';

export const MOBILE_CATALOG_PATH = resolve(__dirname, '../../../mobile/assets/catalog/catalog.json');
export const catalogJson = () => JSON.stringify(CATALOG, null, 2) + '\n';

if (require.main === module) {
  mkdirSync(dirname(MOBILE_CATALOG_PATH), { recursive: true });
  writeFileSync(MOBILE_CATALOG_PATH, catalogJson());
  console.log(`Wrote ${MOBILE_CATALOG_PATH}`);
}
