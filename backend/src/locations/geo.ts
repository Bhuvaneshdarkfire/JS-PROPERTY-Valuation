/**
 * Geodesy helpers. Coordinates are stored at 8 decimal places (≈1 mm); that value is the
 * single canonical copy shown everywhere, rounded only for display.
 */
export const COORD_DECIMALS = 8;
/** Display precision used in the app, admin site, stamps and reports. */
export const DISPLAY_DECIMALS = 7;

const R = 6_371_008.8; // mean Earth radius (m)
const rad = (d: number) => (d * Math.PI) / 180;

/** Great-circle distance in metres (haversine). */
export function haversineM(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const dLat = rad(lat2 - lat1);
  const dLng = rad(lng2 - lng1);
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(rad(lat1)) * Math.cos(rad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(a)));
}

export const validLat = (v: number) => Number.isFinite(v) && v >= -90 && v <= 90;
export const validLng = (v: number) => Number.isFinite(v) && v >= -180 && v <= 180;

/** Canonical stored string for a coordinate (8 dp). */
export const canonical = (v: number) => v.toFixed(COORD_DECIMALS);

export function formatCoord(v: number | string | { toString(): string } | null | undefined, dp = DISPLAY_DECIMALS): string {
  if (v == null) return '—';
  const n = typeof v === 'number' ? v : Number(v.toString());
  return Number.isFinite(n) ? n.toFixed(dp) : '—';
}

export const formatLatLng = (lat: unknown, lng: unknown) => `${formatCoord(lat as number)}, ${formatCoord(lng as number)}`;

export function compassPoint(deg: number | null | undefined): string | null {
  if (deg == null || !Number.isFinite(deg)) return null;
  const pts = ['N', 'NNE', 'NE', 'ENE', 'E', 'ESE', 'SE', 'SSE', 'S', 'SSW', 'SW', 'WSW', 'W', 'WNW', 'NW', 'NNW'];
  const d = ((deg % 360) + 360) % 360;
  return `${pts[Math.round(d / 22.5) % 16]} ${Math.round(d)}°`;
}

export interface VerificationThresholds { nearbyM: number; reviewM: number }

export function thresholds(): VerificationThresholds {
  const nearbyM = Number(process.env.LOCATION_NEARBY_M ?? 20);
  const reviewM = Number(process.env.LOCATION_REVIEW_M ?? 50);
  return { nearbyM: nearbyM > 0 ? nearbyM : 20, reviewM: reviewM > nearbyM ? reviewM : Math.max(50, nearbyM * 2) };
}

export type Verification = 'NEARBY' | 'REVIEW' | 'MISMATCH' | 'NO_REFERENCE';

/**
 * Classifies a capture against the assigned point. GPS uncertainty is given the benefit of the
 * doubt (distance minus accuracy), but a fix too poor to judge is never called "nearby".
 * A result is advice for review — nothing is rejected automatically.
 */
export function classify(distanceM: number | null, accuracyM: number | null | undefined, t: VerificationThresholds = thresholds()): Verification {
  if (distanceM == null) return 'NO_REFERENCE';
  const acc = accuracyM != null && accuracyM > 0 ? accuracyM : 0;
  const best = Math.max(0, distanceM - acc);
  if (best <= t.nearbyM) return acc > t.reviewM ? 'REVIEW' : 'NEARBY';
  if (best <= t.reviewM) return 'REVIEW';
  return 'MISMATCH';
}

/** IST date/time for stamps and reports. */
export function istDateTime(d: Date): { date: string; time: string } {
  const date = new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Kolkata', day: '2-digit', month: 'short', year: 'numeric' }).format(d);
  const time = new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Kolkata', hour: '2-digit', minute: '2-digit', second: '2-digit', hour12: false }).format(d);
  return { date, time: `${time} IST` };
}

/** Stamp time like a GPS map camera, in IST: "Sat, 19 Dec 2026  10:00:00 AM IST (GMT+05:30)". */
export function istStampTime(d: Date): string {
  const f = (o: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Kolkata', ...o }).format(d);
  const time = f({ hour: '2-digit', minute: '2-digit', second: '2-digit', hour12: true }).toUpperCase();
  return `${f({ weekday: 'short' })}, ${f({ day: '2-digit', month: 'short', year: 'numeric' })}  ${time} IST (GMT+05:30)`;
}

/** OSM-style slippy-map tile math. */
export function lngLatToTile(lat: number, lng: number, z: number) {
  const n = 2 ** z;
  const x = ((lng + 180) / 360) * n;
  const latR = rad(lat);
  const y = ((1 - Math.log(Math.tan(latR) + 1 / Math.cos(latR)) / Math.PI) / 2) * n;
  return { x, y };
}
