import { HttpStatus, Injectable, Logger } from '@nestjs/common';
import { AppError } from '../common/utils/errors';
import { Address, fromNominatim } from './address';
import { validLat, validLng } from './geo';

/** Provider abstraction: only coordinates are ever sent to a provider. */
export interface ReverseGeocoder {
  readonly name: string;
  reverse(lat: number, lng: number): Promise<Address | null>;
}

/**
 * Nominatim-compatible provider (self-hosted Nominatim, LocationIQ, or another compatible service).
 * Configure GEOCODER_URL (the /reverse endpoint), optional GEOCODER_KEY, GEOCODER_USER_AGENT.
 * There is no default public server: public OSM Nominatim is not to be used for production volume.
 */
export class NominatimGeocoder implements ReverseGeocoder {
  readonly name: string;
  constructor(private readonly url: string, private readonly key?: string, private readonly userAgent = 'JS-Property-Valuation-Platform') {
    this.name = `nominatim:${new URL(url).host}`;
  }
  async reverse(lat: number, lng: number): Promise<Address | null> {
    const u = new URL(this.url);
    u.searchParams.set('format', 'jsonv2');
    u.searchParams.set('lat', lat.toFixed(6));
    u.searchParams.set('lon', lng.toFixed(6));
    u.searchParams.set('addressdetails', '1');
    u.searchParams.set('zoom', '18');
    u.searchParams.set('accept-language', 'en');
    if (this.key) u.searchParams.set('key', this.key);
    const res = await fetch(u, { headers: { 'User-Agent': this.userAgent, Accept: 'application/json' }, signal: AbortSignal.timeout(8000) });
    if (!res.ok) throw new Error(`geocoder HTTP ${res.status}`);
    const body = (await res.json()) as { error?: string; display_name?: string; address?: Record<string, string>; name?: string };
    if (body.error) return null; // e.g. "Unable to geocode" — no address here
    return fromNominatim(body);
  }
}

interface CacheEntry { at: number; value: Address | null }

@Injectable()
export class GeocodingService {
  private readonly logger = new Logger(GeocodingService.name);
  private readonly cache = new Map<string, CacheEntry>();
  private readonly inflight = new Map<string, Promise<Address | null>>();
  private queue: Promise<unknown> = Promise.resolve();
  private last = 0;
  provider: ReverseGeocoder | null;

  constructor() {
    const url = process.env.GEOCODER_URL?.trim();
    this.provider = url ? new NominatimGeocoder(url, process.env.GEOCODER_KEY || undefined, process.env.GEOCODER_USER_AGENT || undefined) : null;
  }

  get configured() { return this.provider != null; }
  /** Cache only when the provider's terms allow it (GEOCODER_CACHE_TTL_S=0 disables). */
  private get ttlMs() { return Math.max(0, Number(process.env.GEOCODER_CACHE_TTL_S ?? 86400)) * 1000; }
  private get minIntervalMs() { return Math.max(0, Number(process.env.GEOCODER_MIN_INTERVAL_MS ?? 1000)); }

  /** Reverse geocodes a point. ~11 m cells share one lookup, so photos at one property reuse the result. */
  async reverse(lat: number, lng: number): Promise<{ address: Address | null; provider: string; cached: boolean }> {
    if (!validLat(lat) || !validLng(lng)) throw new AppError(HttpStatus.BAD_REQUEST, 'INVALID_COORDINATES', 'Latitude must be -90..90 and longitude -180..180');
    if (!this.provider) throw new AppError(HttpStatus.SERVICE_UNAVAILABLE, 'GEOCODER_NOT_CONFIGURED', 'Address lookup is not configured on the server');
    const key = `${lat.toFixed(4)},${lng.toFixed(4)}`;
    const hit = this.cache.get(key);
    if (hit && Date.now() - hit.at < this.ttlMs) return { address: hit.value, provider: this.provider.name, cached: true };
    let p = this.inflight.get(key);
    if (!p) {
      p = this.throttled(() => this.provider!.reverse(lat, lng));
      this.inflight.set(key, p);
      p.finally(() => this.inflight.delete(key)).catch(() => undefined);
    }
    try {
      const value = await p;
      if (this.ttlMs > 0) {
        this.cache.set(key, { at: Date.now(), value });
        if (this.cache.size > 5000) this.cache.delete(this.cache.keys().next().value!);
      }
      return { address: value, provider: this.provider.name, cached: false };
    } catch (e) {
      this.logger.warn(`reverse geocoding failed: ${(e as Error).message}`);
      throw new AppError(HttpStatus.BAD_GATEWAY, 'GEOCODER_FAILED', 'Address lookup failed; try again later');
    }
  }

  /** Serializes provider calls with a minimum interval (usage policies of most providers). */
  private throttled<T>(fn: () => Promise<T>): Promise<T> {
    const run = this.queue.then(async () => {
      const wait = this.last + this.minIntervalMs - Date.now();
      if (wait > 0) await new Promise((r) => setTimeout(r, wait));
      this.last = Date.now();
      return fn();
    });
    this.queue = run.catch(() => undefined);
    return run;
  }
}
