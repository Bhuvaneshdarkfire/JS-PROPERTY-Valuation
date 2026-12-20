/** Structured address fields (Indian formats supported). Only fields a provider returns are filled. */
export const ADDRESS_KEYS = [
  'buildingName', 'doorNumber', 'street', 'road', 'locality', 'neighbourhood', 'village', 'town', 'city',
  'subdistrict', 'district', 'state', 'postcode', 'country', 'formatted',
] as const;
export type AddressKey = (typeof ADDRESS_KEYS)[number];
export type Address = Partial<Record<AddressKey, string>>;

/** Keeps only known keys with non-empty strings (trimmed, max 300 chars). Returns null when nothing is left. */
export function cleanAddress(input: unknown): Address | null {
  if (!input || typeof input !== 'object' || Array.isArray(input)) return null;
  const out: Address = {};
  for (const k of ADDRESS_KEYS) {
    const v = (input as Record<string, unknown>)[k];
    if (typeof v === 'string' && v.trim()) out[k] = v.trim().slice(0, 300);
  }
  return Object.keys(out).length ? out : null;
}

const dedupe = (parts: (string | null | undefined)[]) => {
  const seen = new Set<string>();
  return parts.filter((p): p is string => {
    const k = p?.trim().toLowerCase();
    if (!k || seen.has(k)) return false;
    seen.add(k);
    return true;
  });
};

/**
 * One readable address line, Indian style: "12, Anna Salai, Teynampet, Chennai, Tamil Nadu 600018, India".
 * Built from the structured fields (no repeated names); the provider's raw text is only a fallback.
 */
export function addressLine(a: Address | null | undefined): string | null {
  if (!a) return null;
  const street = [a.doorNumber, a.street ?? a.road].filter(Boolean).join(', ');
  const city = a.city ?? a.town ?? a.village;
  const stateLine = [a.state, a.postcode].filter(Boolean).join(' ');
  const parts = dedupe([a.buildingName, street, a.locality ?? a.neighbourhood, city, a.district !== city ? a.district : null, stateLine, a.country]);
  if (parts.length >= 2) return parts.join(', ');
  return a.formatted?.trim() || parts[0] || null;
}

/** Short place headline like a GPS map camera: "Chennai, Tamil Nadu, India". */
export function placeTitle(a: Address | null | undefined): string | null {
  if (!a) return null;
  const parts = dedupe([a.city ?? a.town ?? a.village ?? a.subdistrict ?? a.district, a.state, a.country]);
  return parts.length ? parts.join(', ') : null;
}

/** Maps a Nominatim-compatible `address` object (OSM tags) to our fields. */
export function fromNominatim(r: { display_name?: string; address?: Record<string, string>; name?: string }): Address | null {
  const a = r.address ?? {};
  return cleanAddress({
    buildingName: a.building ?? a.amenity ?? a.shop ?? a.office ?? (r.name && r.name !== a.road ? r.name : undefined),
    doorNumber: a.house_number,
    street: a.street,
    road: a.road ?? a.pedestrian ?? a.residential,
    locality: a.suburb ?? a.quarter ?? a.city_district,
    neighbourhood: a.neighbourhood ?? a.hamlet,
    village: a.village,
    town: a.town,
    city: a.city ?? a.municipality,
    subdistrict: a.subdistrict ?? a.county,
    district: a.state_district ?? a.district,
    state: a.state,
    postcode: a.postcode,
    country: a.country,
    formatted: r.display_name,
  });
}
