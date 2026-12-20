/**
 * Map provider configuration (OpenStreetMap-style raster tiles by default; any XYZ provider works).
 * No public tile server is used unless configured. A Google Maps provider would be a separate
 * implementation on the clients behind the same MapTileProvider interface.
 */
export interface MapsConfig {
  tileUrl: string | null;
  attribution: string;
  maxZoom: number;
  subdomains: string[];
  /** Optional satellite imagery layer and a transparent place-name overlay for it. */
  satelliteUrl: string | null;
  satelliteAttribution: string;
  satelliteMaxZoom: number;
  labelsUrl: string | null;
  /** Provider terms allow embedding map images in stamps/reports (static thumbnails). */
  allowEmbed: boolean;
  geocoderConfigured: boolean;
}

export function mapsConfig(geocoderConfigured: boolean): MapsConfig {
  const tileUrl = process.env.MAP_TILE_URL?.trim() || null;
  const satelliteUrl = process.env.MAP_SATELLITE_URL?.trim() || null;
  return {
    tileUrl,
    attribution: process.env.MAP_TILE_ATTRIBUTION?.trim() || (tileUrl ? '© OpenStreetMap contributors' : ''),
    maxZoom: Number(process.env.MAP_TILE_MAX_ZOOM ?? 19) || 19,
    subdomains: (process.env.MAP_TILE_SUBDOMAINS ?? '').split(',').map((s) => s.trim()).filter(Boolean),
    satelliteUrl,
    satelliteAttribution: process.env.MAP_SATELLITE_ATTRIBUTION?.trim() || '',
    satelliteMaxZoom: Number(process.env.MAP_SATELLITE_MAX_ZOOM ?? 19) || 19,
    labelsUrl: (satelliteUrl && process.env.MAP_LABELS_URL?.trim()) || null,
    allowEmbed: !!(tileUrl || satelliteUrl) && process.env.MAP_ALLOW_EMBED === 'true',
    geocoderConfigured,
  };
}

/** Client-side location rules served with the form definitions. */
export function locationRules() {
  const n = (k: string, d: number) => (Number(process.env[k]) > 0 ? Number(process.env[k]) : d);
  return {
    accuracyBands: [
      { maxM: n('GPS_EXCELLENT_M', 5), label: 'Excellent' },
      { maxM: n('GPS_GOOD_M', 10), label: 'Good' },
      { maxM: n('GPS_MODERATE_M', 20), label: 'Moderate' },
      { maxM: n('GPS_POOR_M', 50), label: 'Poor' },
    ],
    maxFixAgeSeconds: n('GPS_MAX_FIX_AGE_S', 30),
    nearbyM: n('LOCATION_NEARBY_M', 20),
    reviewM: n('LOCATION_REVIEW_M', 50),
    displayDecimals: 7,
  };
}
