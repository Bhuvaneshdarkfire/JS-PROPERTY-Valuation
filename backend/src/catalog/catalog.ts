/**
 * Central catalogue shared by the API, the admin web app and the mobile app:
 * photo categories, drawing materials, line styles, fill patterns and symbols.
 *
 * This file is the single source of truth. It is served to clients from
 * GET /api/v1/config/form-definitions (key `catalog`), and the mobile app
 * bundles an identical copy at mobile/assets/catalog/catalog.json, written by
 * `npm run catalog:export`. A unit test (catalog.spec.ts) fails when the copy
 * is out of date. IDs are stable: never rename or reuse one.
 */

// ─────────────────────────── Photo categories ───────────────────────────

export interface PhotoSubcategory { id: string; label: string }
export interface PhotoCategory {
  id: string;
  label: string;
  /** Material Symbols icon name (mobile) — purely presentational. */
  icon: string;
  /** Legacy AttachmentCategory value stored alongside the new fields. */
  legacy: 'EXTERIOR_PHOTO' | 'INTERIOR_PHOTO' | 'SITE_PHOTO';
  /** Position in the PDF report (ascending). */
  reportOrder: number;
  subcategories: PhotoSubcategory[];
}

const sub = (...labels: string[]): PhotoSubcategory[] =>
  labels.map((label) => ({ id: label.toUpperCase().replace(/[^A-Z0-9]+/g, '_').replace(/^_|_$/g, ''), label }));

export const PHOTO_CATEGORIES: PhotoCategory[] = [
  { id: 'FRONT_EXTERIOR', label: 'Front Exterior', icon: 'home', legacy: 'EXTERIOR_PHOTO', reportOrder: 1,
    subcategories: sub('Front elevation', 'Main entrance', 'Main gate', 'Front compound wall', 'Front open space', 'Property name board') },
  { id: 'REAR_EXTERIOR', label: 'Rear Exterior', icon: 'home_work', legacy: 'EXTERIOR_PHOTO', reportOrder: 4,
    subcategories: sub('Rear elevation', 'Backyard', 'Rear entrance', 'Rear compound wall', 'Rear open space') },
  { id: 'SIDE_EXTERIOR', label: 'Side Exterior', icon: 'view_sidebar', legacy: 'EXTERIOR_PHOTO', reportOrder: 3,
    subcategories: sub('Left side elevation', 'Right side elevation', 'Left setback', 'Right setback', 'Side passage') },
  { id: 'ROAD_ACCESS', label: 'Road & Access Way', icon: 'add_road', legacy: 'SITE_PHOTO', reportOrder: 2,
    subcategories: sub('Main road', 'Approach road', 'Property access road', 'Access way', 'Road facing property', 'Road width', 'Road connectivity', 'Street view', 'Nearby junction', 'Approach landmark') },
  { id: 'INTERIORS', label: 'Interiors', icon: 'chair', legacy: 'INTERIOR_PHOTO', reportOrder: 5,
    subcategories: sub('Entrance', 'Living room', 'Hall', 'Bedroom', 'Kitchen', 'Dining room', 'Bathroom', 'Toilet', 'Balcony', 'Utility area', 'Store room', 'Interior passage', 'Interior staircase') },
  { id: 'STRUCTURE', label: 'Building Structure', icon: 'foundation', legacy: 'SITE_PHOTO', reportOrder: 6,
    subcategories: sub('Foundation', 'Pillars', 'Walls', 'Flooring', 'Ceiling', 'Roof', 'Terrace', 'Staircase', 'Construction quality', 'Construction progress') },
  { id: 'BOUNDARY', label: 'Property Boundary', icon: 'fence', legacy: 'SITE_PHOTO', reportOrder: 7,
    subcategories: sub('Front boundary', 'Rear boundary', 'Left boundary', 'Right boundary', 'Compound wall', 'Fencing', 'Boundary stones', 'Survey markers') },
  { id: 'SURROUNDINGS', label: 'Surroundings', icon: 'location_city', legacy: 'SITE_PHOTO', reportOrder: 8,
    subcategories: sub('Neighbouring buildings', 'Nearby vacant land', 'Commercial surroundings', 'Residential surroundings', 'Nearby landmarks', 'Locality overview') },
  { id: 'UTILITIES', label: 'Utilities', icon: 'water_drop', legacy: 'SITE_PHOTO', reportOrder: 9,
    subcategories: sub('Water supply', 'Electricity connection', 'Drainage', 'Borewell', 'Water tank', 'Septic tank', 'Parking facilities') },
  { id: 'LAND_PLOT', label: 'Land & Plot', icon: 'landscape', legacy: 'SITE_PHOTO', reportOrder: 10,
    subcategories: sub('Full plot view', 'Vacant land', 'Agricultural land', 'Plot corners', 'Land development', 'Terrain', 'Plot access') },
  { id: 'DAMAGES', label: 'Damages & Observations', icon: 'report', legacy: 'SITE_PHOTO', reportOrder: 11,
    subcategories: sub('Structural cracks', 'Water leakage', 'Dampness', 'Damaged walls', 'Incomplete construction', 'Other defects') },
  { id: 'OTHER_EVIDENCE', label: 'Other Evidence', icon: 'photo_library', legacy: 'SITE_PHOTO', reportOrder: 12,
    subcategories: sub('Additional photographs', 'Supporting evidence', 'Miscellaneous photographs') },
];

/** Photos uploaded before categories existed are shown under this label. */
export const UNCLASSIFIED = { id: 'UNCLASSIFIED', label: 'Unclassified' } as const;

/** Floors offered when tagging a photo. "FLOOR_<n>" (n ≥ 4) is also accepted. */
export const PHOTO_FLOORS = [
  { id: 'BASEMENT', label: 'Basement' },
  { id: 'GROUND', label: 'Ground floor' },
  { id: 'FIRST', label: 'First floor' },
  { id: 'SECOND', label: 'Second floor' },
  { id: 'THIRD', label: 'Third floor' },
  { id: 'TERRACE', label: 'Terrace' },
];
export const FLOOR_PATTERN = /^(BASEMENT|GROUND|FIRST|SECOND|THIRD|TERRACE|FLOOR_([4-9]|[1-9][0-9]))$/;

export function floorLabel(id: string | null | undefined): string | null {
  if (!id) return null;
  const f = PHOTO_FLOORS.find((x) => x.id === id);
  if (f) return f.label;
  const m = /^FLOOR_(\d+)$/.exec(id);
  return m ? `Floor ${m[1]}` : id;
}

export const photoCategory = (id: string | null | undefined) => PHOTO_CATEGORIES.find((c) => c.id === id);
export function isValidPhotoTag(categoryId: string, subcategoryId?: string | null): boolean {
  const c = photoCategory(categoryId);
  if (!c) return false;
  return subcategoryId == null || c.subcategories.some((s) => s.id === subcategoryId);
}

// ─────────────────────────── Drawing styles ───────────────────────────

/**
 * Pattern tiles are drawn in model units, repeated across the shape and
 * clipped to the polygon. Primitives (all coordinates inside a size×size tile):
 *   ["l", x1, y1, x2, y2]        line
 *   ["c", cx, cy, r]             filled dot
 *   ["p", x1, y1, x2, y2, …]     open polyline
 */
export type TilePrimitive = ['l', number, number, number, number] | ['c', number, number, number] | ['p', ...number[]];
export interface FillPattern { id: string; label: string; size: number; tile: TilePrimitive[] }

export const FILL_PATTERNS: FillPattern[] = [
  { id: 'none', label: 'None', size: 16, tile: [] },
  { id: 'solid', label: 'Solid fill', size: 16, tile: [] },
  { id: 'diagonal', label: 'Diagonal hatching', size: 12, tile: [['l', 0, 12, 12, 0], ['l', -3, 3, 3, -3], ['l', 9, 15, 15, 9]] },
  { id: 'crosshatch', label: 'Cross hatching', size: 12, tile: [['l', 0, 12, 12, 0], ['l', 0, 0, 12, 12]] },
  { id: 'dots', label: 'Dotted pattern', size: 10, tile: [['c', 5, 5, 1.2]] },
  { id: 'brick', label: 'Brick pattern', size: 16, tile: [['l', 0, 0, 16, 0], ['l', 0, 8, 16, 8], ['l', 0, 0, 0, 8], ['l', 8, 8, 8, 16]] },
  { id: 'tile', label: 'Tile pattern', size: 14, tile: [['l', 0, 0, 14, 0], ['l', 0, 0, 0, 14]] },
  { id: 'concrete', label: 'Concrete pattern', size: 18, tile: [['c', 3, 4, 0.9], ['c', 12, 2, 0.7], ['c', 8, 10, 1.1], ['c', 15, 13, 0.8], ['c', 4, 15, 0.7], ['p', 10, 15, 12, 17, 14, 15, 10, 15]] },
  { id: 'grass', label: 'Grass pattern', size: 14, tile: [['p', 2, 9, 4, 5, 6, 9], ['p', 9, 13, 11, 9, 13, 13]] },
  { id: 'waves', label: 'Water waves', size: 16, tile: [['p', 0, 8, 4, 5, 8, 8, 12, 11, 16, 8]] },
];

export interface DrawingMaterial { id: string; label: string; fill: string; opacity: number; pattern: string; border: string; borderWidth: number; lineStyle: string }

export const DRAWING_MATERIALS: DrawingMaterial[] = [
  { id: 'empty', label: 'Empty / transparent', fill: '#FFFFFF', opacity: 0, pattern: 'none', border: '#2563EB', borderWidth: 2.5, lineStyle: 'property_boundary' },
  { id: 'residential', label: 'Residential building', fill: '#DBEAFE', opacity: 0.55, pattern: 'diagonal', border: '#2563EB', borderWidth: 2.5, lineStyle: 'exterior_wall' },
  { id: 'concrete', label: 'Concrete', fill: '#E2E8F0', opacity: 0.7, pattern: 'concrete', border: '#475569', borderWidth: 2.5, lineStyle: 'exterior_wall' },
  { id: 'brick', label: 'Brick', fill: '#FECACA', opacity: 0.55, pattern: 'brick', border: '#B91C1C', borderWidth: 2.5, lineStyle: 'exterior_wall' },
  { id: 'rcc', label: 'RCC structure', fill: '#CBD5E1', opacity: 0.6, pattern: 'crosshatch', border: '#334155', borderWidth: 3, lineStyle: 'exterior_wall' },
  { id: 'tile_floor', label: 'Tile flooring', fill: '#FEF3C7', opacity: 0.6, pattern: 'tile', border: '#B45309', borderWidth: 2, lineStyle: 'interior_wall' },
  { id: 'agricultural', label: 'Agricultural land', fill: '#D9F99D', opacity: 0.5, pattern: 'grass', border: '#4D7C0F', borderWidth: 2, lineStyle: 'property_boundary' },
  { id: 'grass', label: 'Grass', fill: '#BBF7D0', opacity: 0.55, pattern: 'grass', border: '#15803D', borderWidth: 2, lineStyle: 'property_boundary' },
  { id: 'soil', label: 'Soil', fill: '#E7D3B5', opacity: 0.6, pattern: 'dots', border: '#92400E', borderWidth: 2, lineStyle: 'property_boundary' },
  { id: 'sand', label: 'Sand', fill: '#FDE68A', opacity: 0.5, pattern: 'dots', border: '#A16207', borderWidth: 2, lineStyle: 'property_boundary' },
  { id: 'vacant_land', label: 'Vacant land', fill: '#F5F5F4', opacity: 0.6, pattern: 'dots', border: '#57534E', borderWidth: 2.5, lineStyle: 'property_boundary' },
  { id: 'asphalt_road', label: 'Asphalt road', fill: '#94A3B8', opacity: 0.6, pattern: 'solid', border: '#334155', borderWidth: 2, lineStyle: 'road_edge' },
  { id: 'concrete_road', label: 'Concrete road', fill: '#E2E8F0', opacity: 0.75, pattern: 'concrete', border: '#64748B', borderWidth: 2, lineStyle: 'road_edge' },
  { id: 'water_body', label: 'Water body', fill: '#BAE6FD', opacity: 0.65, pattern: 'waves', border: '#0369A1', borderWidth: 2, lineStyle: 'property_boundary' },
  { id: 'parking', label: 'Parking area', fill: '#E0E7FF', opacity: 0.55, pattern: 'tile', border: '#4338CA', borderWidth: 2, lineStyle: 'interior_wall' },
  { id: 'garden', label: 'Garden', fill: '#DCFCE7', opacity: 0.6, pattern: 'grass', border: '#16A34A', borderWidth: 2, lineStyle: 'fence' },
  { id: 'proposed', label: 'Proposed construction', fill: '#FFFFFF', opacity: 0, pattern: 'diagonal', border: '#D97706', borderWidth: 2, lineStyle: 'dashed_boundary' },
  { id: 'existing', label: 'Existing construction', fill: '#CCFBF1', opacity: 0.55, pattern: 'solid', border: '#0D9488', borderWidth: 2.5, lineStyle: 'exterior_wall' },
];

export interface LineStyle { id: string; label: string; color: string; width: number; dash: number[] | null }

export const LINE_STYLES: LineStyle[] = [
  { id: 'property_boundary', label: 'Property boundary', color: '#2563EB', width: 3, dash: null },
  { id: 'compound_wall', label: 'Compound wall', color: '#334155', width: 4.5, dash: null },
  { id: 'interior_wall', label: 'Interior wall', color: '#475569', width: 2, dash: null },
  { id: 'exterior_wall', label: 'Exterior wall', color: '#1E3A8A', width: 3.5, dash: null },
  { id: 'road_edge', label: 'Road edge', color: '#78350F', width: 2, dash: [12, 4, 2, 4] },
  { id: 'fence', label: 'Fence', color: '#15803D', width: 2, dash: [6, 3] },
  { id: 'dashed_boundary', label: 'Dashed boundary', color: '#2563EB', width: 2.5, dash: [10, 6] },
  { id: 'drainage', label: 'Drainage line', color: '#0284C7', width: 2, dash: [4, 3] },
  { id: 'measurement', label: 'Measurement line', color: '#0D9488', width: 1.5, dash: null },
  { id: 'reference', label: 'Reference line', color: '#94A3B8', width: 1.5, dash: [14, 4, 2, 4] },
];

/**
 * Symbol shapes in a unit box from -1 to 1 (y down), scaled by the symbol's
 * size and rotated about its anchor. Symbols are annotations only: they never
 * carry a physical dimension.
 *   ["l", x1, y1, x2, y2]               line
 *   ["r", x, y, w, h]                   rectangle outline
 *   ["c", cx, cy, r]                    circle outline
 *   ["f", x1, y1, x2, y2, …]            filled polygon
 *   ["a", cx, cy, r, startDeg, sweepDeg] arc (degrees, clockwise from +x)
 *   ["t", x, y, text]                   centred label (height ≈ 0.7 units)
 */
export type SymbolPrimitive =
  | ['l', number, number, number, number]
  | ['r', number, number, number, number]
  | ['c', number, number, number]
  | ['f', ...number[]]
  | ['a', number, number, number, number, number]
  | ['t', number, number, string];
export interface DrawingSymbol { id: string; label: string; icon: string; color: string; parts: SymbolPrimitive[] }

export const DRAWING_SYMBOLS: DrawingSymbol[] = [
  { id: 'door', label: 'Door', icon: 'door_front', color: '#1E3A8A', parts: [['l', -1, 1, -1, -1], ['a', -1, 1, 2, 270, 90], ['l', -1, 1, 1, 1]] },
  { id: 'window', label: 'Window', icon: 'window', color: '#1E3A8A', parts: [['r', -1, -0.25, 2, 0.5], ['l', -1, 0, 1, 0], ['l', 0, -0.25, 0, 0.25]] },
  { id: 'gate', label: 'Gate', icon: 'fence', color: '#334155', parts: [['l', -1, 1, -1, -0.2], ['l', 1, 1, 1, -0.2], ['a', -1, 1, 1, 270, 90], ['a', 1, 1, 1, 180, 90], ['l', -1, 1, 1, 1]] },
  { id: 'staircase', label: 'Staircase', icon: 'stairs', color: '#334155', parts: [['r', -0.6, -1, 1.2, 2], ['l', -0.6, -0.6, 0.6, -0.6], ['l', -0.6, -0.2, 0.6, -0.2], ['l', -0.6, 0.2, 0.6, 0.2], ['l', -0.6, 0.6, 0.6, 0.6], ['l', 0, 0.9, 0, -0.9], ['f', -0.2, -0.6, 0.2, -0.6, 0, -0.95]] },
  { id: 'north_arrow', label: 'North arrow', icon: 'north', color: '#0F172A', parts: [['f', 0, -1, 0.45, 0.6, 0, 0.3, -0.45, 0.6], ['t', 0, 1, 'N']] },
  { id: 'road_arrow', label: 'Road direction', icon: 'arrow_right_alt', color: '#78350F', parts: [['l', -1, 0, 0.6, 0], ['f', 1, 0, 0.4, -0.4, 0.4, 0.4]] },
  { id: 'parking', label: 'Vehicle parking', icon: 'local_parking', color: '#4338CA', parts: [['r', -0.9, -0.9, 1.8, 1.8], ['t', 0, 0, 'P']] },
  { id: 'tree', label: 'Tree', icon: 'park', color: '#15803D', parts: [['c', 0, 0, 0.9], ['c', 0, 0, 0.15], ['l', -0.5, -0.5, 0.5, 0.5], ['l', -0.5, 0.5, 0.5, -0.5]] },
  { id: 'well', label: 'Well', icon: 'water', color: '#0369A1', parts: [['c', 0, 0, 0.9], ['c', 0, 0, 0.6], ['t', 0, 0, 'W']] },
  { id: 'water_tank', label: 'Water tank', icon: 'water_damage', color: '#0369A1', parts: [['r', -0.9, -0.7, 1.8, 1.4], ['t', 0, 0, 'WT']] },
  { id: 'electric_pole', label: 'Electricity pole', icon: 'electric_bolt', color: '#B45309', parts: [['c', 0, 0, 0.5], ['l', -0.9, 0, 0.9, 0], ['l', 0, -0.9, 0, 0.9], ['t', 0, 1.05, 'EB']] },
  { id: 'toilet', label: 'Toilet', icon: 'wc', color: '#334155', parts: [['r', -0.9, -0.9, 1.8, 1.8], ['t', 0, 0, 'WC']] },
  { id: 'kitchen', label: 'Kitchen', icon: 'kitchen', color: '#334155', parts: [['r', -0.9, -0.5, 1.8, 1], ['c', -0.45, 0, 0.25], ['c', 0.45, 0, 0.25]] },
  { id: 'bedroom', label: 'Bedroom', icon: 'bed', color: '#334155', parts: [['r', -0.7, -1, 1.4, 2], ['r', -0.55, -0.85, 1.1, 0.45], ['l', -0.7, -0.25, 0.7, -0.25]] },
  { id: 'boundary_marker', label: 'Boundary marker', icon: 'flag', color: '#DC2626', parts: [['f', 0, -0.9, 0.8, 0, 0, 0.9, -0.8, 0], ['l', -1, 0, 1, 0]] },
];

export const AREA_DISPLAY_UNITS = [
  { id: 'SQFT', label: 'sq ft', perSqft: 1 },
  { id: 'SQM', label: 'sq m', perSqft: 0.09290304 },
  { id: 'CENT', label: 'cents', perSqft: 1 / 435.6 },
  { id: 'ACRE', label: 'acres', perSqft: 1 / 43560 },
] as const;

export const CATALOG = {
  catalogVersion: 1,
  photoCategories: PHOTO_CATEGORIES,
  unclassified: UNCLASSIFIED,
  photoFloors: PHOTO_FLOORS,
  fillPatterns: FILL_PATTERNS,
  materials: DRAWING_MATERIALS,
  lineStyles: LINE_STYLES,
  symbols: DRAWING_SYMBOLS,
  areaDisplayUnits: AREA_DISPLAY_UNITS,
};
