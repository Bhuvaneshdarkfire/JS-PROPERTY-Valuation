import { existsSync, readFileSync } from 'fs';
import { CATALOG, DRAWING_MATERIALS, FILL_PATTERNS, LINE_STYLES, PHOTO_CATEGORIES, DRAWING_SYMBOLS, floorLabel, isValidPhotoTag, FLOOR_PATTERN } from './catalog';
import { MOBILE_CATALOG_PATH, catalogJson } from '../cli/export-catalog';

describe('shared catalogue', () => {
  it('has unique, stable-looking ids', () => {
    for (const list of [PHOTO_CATEGORIES, DRAWING_MATERIALS, LINE_STYLES, FILL_PATTERNS, DRAWING_SYMBOLS] as { id: string }[][]) {
      const ids = list.map((x) => x.id);
      expect(new Set(ids).size).toBe(ids.length);
    }
    for (const c of PHOTO_CATEGORIES) {
      expect(c.id).toMatch(/^[A-Z_]+$/);
      const subs = c.subcategories.map((s) => s.id);
      expect(new Set(subs).size).toBe(subs.length);
    }
  });

  it('materials reference existing patterns and line styles', () => {
    for (const m of DRAWING_MATERIALS) {
      expect(FILL_PATTERNS.some((p) => p.id === m.pattern)).toBe(true);
      expect(LINE_STYLES.some((l) => l.id === m.lineStyle)).toBe(true);
      expect(m.opacity).toBeGreaterThanOrEqual(0);
      expect(m.opacity).toBeLessThanOrEqual(1);
    }
  });

  it('validates photo tags and floors', () => {
    expect(isValidPhotoTag('FRONT_EXTERIOR', 'FRONT_ELEVATION')).toBe(true);
    expect(isValidPhotoTag('FRONT_EXTERIOR', 'KITCHEN')).toBe(false);
    expect(isValidPhotoTag('NOPE')).toBe(false);
    expect(FLOOR_PATTERN.test('FLOOR_7')).toBe(true);
    expect(FLOOR_PATTERN.test('FLOOR_2')).toBe(false);
    expect(floorLabel('FIRST')).toBe('First floor');
    expect(floorLabel('FLOOR_12')).toBe('Floor 12');
  });

  it('mobile bundled copy is up to date (run `npm run catalog:export`)', () => {
    expect(existsSync(MOBILE_CATALOG_PATH)).toBe(true);
    expect(readFileSync(MOBILE_CATALOG_PATH, 'utf8')).toBe(catalogJson());
    expect(CATALOG.catalogVersion).toBe(1);
  });
});
