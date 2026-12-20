import { HttpStatus, Inject, Injectable, Logger, NotFoundException } from '@nestjs/common';
import sharp, { type OverlayOptions } from 'sharp';
import { PrismaService } from '../prisma/prisma.service';
import { CaseAccessService } from '../cases/case-access.service';
import { AuthUser } from '../common/decorators/auth.decorators';
import { AppError } from '../common/utils/errors';
import { STORAGE_PROVIDER, StorageProvider } from '../storage/storage.provider';
import { photoCategory } from '../catalog/catalog';
import { Address, addressLine, placeTitle } from './address';
import { compassPoint, formatCoord, istStampTime, lngLatToTile } from './geo';
import { mapsConfig } from './maps-config';

const esc = (s: string) => s.replace(/[&<>"']/g, (ch) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[ch]!);
const PHOTO = ['EXTERIOR_PHOTO', 'INTERIOR_PHOTO', 'SITE_PHOTO'];
/** Addresses looked up later than this after capture are labelled as such. */
const LATE_ADDRESS_MS = 10 * 60 * 1000;

export interface StampInput {
  width: number;
  height: number;
  company: string;
  ticket: string | null;
  financeCompany: string | null;
  category: string | null;
  latitude: string | null;
  longitude: string | null;
  accuracyM: number | null;
  place?: string | null;
  address: string | null;
  addressLate: boolean;
  capturedAt: Date | null;
  headingDeg: number | null;
  source: string | null;
  attribution: string | null;
}

/** Lines of the information panel; also used by tests and the PDF. */
export function stampLines(s: StampInput): string[] {
  // Layout of a GPS map camera: place headline, full address, coordinates, time; then the case.
  const coords = s.latitude && s.longitude ? `Lat ${formatCoord(s.latitude)}°  Long ${formatCoord(s.longitude)}°${s.accuracyM != null ? `  ±${Math.round(s.accuracyM)} m` : ''}` : 'GPS location not available';
  return [
    s.address ? (s.place ?? '') : '',
    s.address ? `${s.address}${s.addressLate ? ' (address looked up after capture)' : ''}` : '',
    coords,
    [s.capturedAt ? istStampTime(s.capturedAt) : 'Capture time not recorded', compassPoint(s.headingDeg), s.source && s.source !== 'GPS' ? `Source: ${s.source}` : null].filter(Boolean).join('  ·  '),
    [s.company, s.ticket].filter(Boolean).join('  ·  '),
    [s.financeCompany, s.category].filter(Boolean).join('  ·  '),
  ].filter(Boolean);
}

/** SVG panel drawn across the bottom; dark translucent background keeps text readable on any photo. */
export function stampSvg(s: StampInput, mapSize: number): { svg: string; panelH: number } {
  const portrait = s.height > s.width;
  const font = Math.max(12, Math.round((portrait ? s.width / 30 : s.width / 48)));
  const pad = Math.round(font * 0.7);
  const lines = stampLines(s);
  const maxChars = Math.floor((s.width - pad * 3 - mapSize) / (font * 0.55));
  const wrapped: string[] = [];
  for (const l of lines) {
    if (l.length <= maxChars) wrapped.push(l);
    else {
      let rest = l;
      while (rest.length > maxChars && wrapped.length < 9) {
        const cut = rest.lastIndexOf(' ', maxChars);
        wrapped.push(rest.slice(0, cut > 10 ? cut : maxChars));
        rest = rest.slice(cut > 10 ? cut + 1 : maxChars);
      }
      wrapped.push(rest);
    }
  }
  const lineH = Math.round(font * 1.35);
  const textH = wrapped.length * lineH + pad * 2 + (s.attribution ? Math.round(font * 0.9) : 0);
  const panelH = Math.min(Math.round(s.height * 0.4), Math.max(textH, mapSize ? mapSize + pad * 2 : 0));
  const x = pad * 2 + mapSize;
  const top = s.height - panelH;
  const text = wrapped
    .map((l, i) => `<text x="${x}" y="${top + pad + lineH * (i + 0.8)}" font-size="${i === 0 ? Math.round(font * 1.1) : font}" font-weight="${i === 0 ? 700 : 400}">${esc(l)}</text>`)
    .join('');
  const attribution = s.attribution ? `<text x="${pad}" y="${s.height - Math.round(pad / 2)}" font-size="${Math.round(font * 0.6)}" fill-opacity="0.85">${esc(s.attribution)}</text>` : '';
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${s.width}" height="${s.height}">
<rect x="0" y="${top}" width="${s.width}" height="${panelH}" fill="#0F172A" fill-opacity="0.62"/>
<rect x="0" y="${top}" width="${s.width}" height="${Math.max(2, Math.round(font / 6))}" fill="#2563EB"/>
<g font-family="DejaVu Sans, Arial, sans-serif" fill="#FFFFFF">${text}${attribution}</g></svg>`;
  return { svg, panelH };
}

@Injectable()
export class StampService {
  private readonly logger = new Logger(StampService.name);
  constructor(private readonly prisma: PrismaService, private readonly access: CaseAccessService, @Inject(STORAGE_PROVIDER) private readonly storage: StorageProvider) {}

  private async photo(user: AuthUser, id: string) {
    const a = await this.prisma.attachment.findFirst({
      where: { id, organizationId: user.organizationId, deletedAt: null },
      include: {
        case: { select: { referenceNo: true, financeCompany: { select: { name: true } } } },
        organization: { select: { name: true } },
        locations: { where: { type: { in: ['PHOTO_CAPTURE', 'IMPORTED_EXIF'] } }, orderBy: { createdAt: 'asc' }, take: 1 },
      },
    });
    if (!a) throw new NotFoundException('Attachment not found');
    await this.access.forRead(user, a.caseId);
    if (!PHOTO.includes(a.category)) throw new AppError(HttpStatus.BAD_REQUEST, 'NOT_A_PHOTO', 'Only photographs can be stamped');
    return a;
  }

  /** Stamped derivative; the original file is never modified. */
  async render(user: AuthUser, id: string): Promise<Buffer> {
    const a = await this.photo(user, id);
    const loc = a.locations[0] ?? null;
    const original = await this.storage.readBuffer(a.storageKey);
    // Apply EXIF orientation so portrait/landscape photos are stamped the right way up.
    const { data: base, info } = await sharp(original).rotate().jpeg({ quality: 90 }).toBuffer({ resolveWithObject: true });
    const cfg = mapsConfig(false);
    const lat = loc ? Number(loc.latitude) : null;
    const lng = loc ? Number(loc.longitude) : null;
    const address = (loc?.confirmedAddress ?? loc?.detectedAddress ?? null) as Address | null;
    const portrait = info.height > info.width;
    const mapSize = cfg.allowEmbed && lat != null && lng != null ? Math.round((portrait ? info.width : info.height) * 0.18) : 0;
    const input: StampInput = {
      width: info.width,
      height: info.height,
      company: a.organization.name,
      ticket: a.case.referenceNo,
      financeCompany: a.case.financeCompany?.name ?? null,
      category: a.photoCategory ? (photoCategory(a.photoCategory)?.label ?? a.photoCategory) : null,
      latitude: loc ? loc.latitude.toString() : null,
      longitude: loc ? loc.longitude.toString() : null,
      accuracyM: loc?.accuracyM != null ? Number(loc.accuracyM) : null,
      place: placeTitle(address),
      address: addressLine(address),
      addressLate: !!(address && loc?.geocodedAt && (loc.capturedAt ?? a.capturedAt) && +loc.geocodedAt - +(loc.capturedAt ?? a.capturedAt)! > LATE_ADDRESS_MS),
      capturedAt: loc?.capturedAt ?? a.capturedAt,
      headingDeg: loc?.headingDeg != null ? Number(loc.headingDeg) : null,
      source: loc?.source ?? null,
      attribution: mapSize ? (cfg.satelliteUrl ? cfg.satelliteAttribution : cfg.attribution) : null,
    };
    const { svg, panelH } = stampSvg(input, mapSize);
    const layers: OverlayOptions[] = [{ input: Buffer.from(svg), top: 0, left: 0 }];
    if (mapSize && lat != null && lng != null) {
      const map = await this.mapThumb(lat, lng, mapSize).catch((e) => {
        this.logger.warn(`map thumbnail skipped: ${(e as Error).message}`);
        return null;
      });
      if (map) layers.push({ input: map, top: info.height - panelH + Math.round((panelH - mapSize) / 2), left: Math.round(mapSize * 0.08) });
    }
    return sharp(base).composite(layers).jpeg({ quality: 85, mozjpeg: true }).toBuffer();
  }

  /** Map image for reports; null unless the provider permits embedding. */
  async mapImage(lat: number, lng: number, size: number): Promise<Buffer | null> {
    return mapsConfig(false).allowEmbed ? this.mapThumb(lat, lng, size) : null;
  }

  /** Small map around the point, only when the tile provider allows embedding. */
  private async mapThumb(lat: number, lng: number, size: number): Promise<Buffer> {
    const cfg = mapsConfig(false);
    const url0 = cfg.satelliteUrl ?? cfg.tileUrl!;
    const z = Math.min(17, cfg.satelliteUrl ? cfg.satelliteMaxZoom : cfg.maxZoom);
    const t = lngLatToTile(lat, lng, z);
    const x0 = Math.floor(t.x - 0.5), y0 = Math.floor(t.y - 0.5);
    const tiles = await Promise.all(
      [[0, 0], [1, 0], [0, 1], [1, 1]].map(async ([dx, dy]) => {
        const sub = cfg.subdomains.length ? cfg.subdomains[(x0 + dx + y0 + dy) % cfg.subdomains.length] : '';
        const url = url0.replace('{z}', String(z)).replace('{x}', String(x0 + dx)).replace('{y}', String(y0 + dy)).replace('{s}', sub);
        const r = await fetch(url, { headers: { 'User-Agent': process.env.GEOCODER_USER_AGENT || 'JS-Property-Valuation-Platform' }, signal: AbortSignal.timeout(6000) });
        if (!r.ok) throw new Error(`tile HTTP ${r.status}`);
        return { input: await sharp(Buffer.from(await r.arrayBuffer())).resize(256, 256).png().toBuffer(), left: dx * 256, top: dy * 256 };
      }),
    );
    const px = Math.round((t.x - x0) * 256), py = Math.round((t.y - y0) * 256);
    const marker = Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512"><circle cx="${px}" cy="${py}" r="9" fill="#DC2626" stroke="#fff" stroke-width="3"/></svg>`);
    const crop = 200;
    const canvas = await sharp({ create: { width: 512, height: 512, channels: 3, background: '#E2E8F0' } }).composite([...tiles, { input: marker, left: 0, top: 0 }]).png().toBuffer();
    return sharp(canvas)
      .extract({ left: Math.max(0, Math.min(512 - crop, px - crop / 2)), top: Math.max(0, Math.min(512 - crop, py - crop / 2)), width: crop, height: crop })
      .resize(size, size)
      .png()
      .toBuffer();
  }

  /** Cached thumbnail stored beside the original (private storage, same access rules). */
  async thumbnail(user: AuthUser, id: string): Promise<Buffer> {
    const a = await this.photo(user, id);
    const key = `${a.storageKey.replace(/\.[a-z0-9]+$/i, '')}.thumb400.jpg`;
    if (await this.storage.getMetadata(key)) return this.storage.readBuffer(key);
    const out = await sharp(await this.storage.readBuffer(a.storageKey)).rotate().resize(400, 400, { fit: 'inside', withoutEnlargement: true }).jpeg({ quality: 72, mozjpeg: true }).toBuffer();
    await this.storage.upload(key, out, 'image/jpeg').catch(() => undefined);
    return out;
  }
}
