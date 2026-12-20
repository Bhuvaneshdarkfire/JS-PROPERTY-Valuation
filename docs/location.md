# GPS camera and property location verification

## Data model
`location_records` (migration `20261219180000_location_records`, additive only) holds every location separately:

| type | created by | meaning |
|---|---|---|
| (assigned) | admin | `case_properties.latitude/longitude`; not copied into `location_records` |
| `ENGINEER_CONFIRMED` | engineer | on-site GPS fix confirmed with an address |
| `MANUAL_CORRECTION` | engineer/admin | map correction; needs `correctsId` and a reason; the original row is never changed; audited |
| `PHOTO_CAPTURE` | upload | the fix taken at shutter time for a GPS camera or system camera photo |
| `IMPORTED_EXIF` | upload | GPS read from a gallery photo's EXIF (never the phone's current position) |
| `IMPORTED_OCR` | engineer | reserved for text read from a photo stamp. Marked unverified; not implemented in the app |

Coordinates are `numeric(11,8)` (8 decimals, ≈1 mm), shown with 7 decimals. Accuracy (metres) is stored and shown separately.

## Single source of coordinates
The app takes **one** fix when the shutter is pressed (`fixAtShutter`). It uses the live fix if it is fresh, otherwise it requests a new one; if that fails it records no location. That one value is used for:
- the on-screen stamp;
- SQLite (`pending_uploads`, rounded to 8 dp);
- the upload form;
- `attachments.latitude/longitude` and `location_records`;
- the API, the admin map, the photo detail views, the stamped copy and the PDF.

`test/locations.e2e-spec.ts` and `mobile/test/gps_location_test.dart` check the chain end to end with `13.08269812, 80.27071834` → `13.0826981, 80.2707183`.

## Rules
- **Accuracy bands (m):** ≤5 Excellent, ≤10 Good, ≤20 Moderate, ≤50 Poor, otherwise Very poor.
- **Verification:**
  - Distance to the assigned point, minus the fix accuracy: ≤20 m Nearby (Review if accuracy is over 50 m), ≤50 m Review, otherwise Potential mismatch.
  - With no assigned point: No reference.
  - Verification is advisory: nothing is rejected automatically. A mismatch asks the engineer for an explanation and the admin reviews it.
- **Mock location:** this is Android's own flag. It is stored and shown as an indicator only.
- **Address:**
  - Reverse geocoding runs on the server (`POST /geo/reverse`) and sends only lat/lng to the configured provider. Results are cached in about 11 m cells, and requests are throttled.
  - Address states: DETECTED, CONFIRMED, CORRECTED, PENDING, UNAVAILABLE.
  - Editing the address never changes coordinates.
  - An address looked up more than 10 minutes after capture is labelled as such.
- **Offline:**
  - Fixes and addresses are queued in SQLite (DB v3).
  - Location records sync idempotently by `clientId`.
  - Pending addresses are resolved after sync from the stored coordinates, never from the phone's position at sync time.

## API
- `GET/POST /cases/:id/locations`
- `PATCH /locations/:id/address|detected-address|explanation`
- `PATCH /locations/:id/review` (admin)
- `GET /attachments/:id/stamped` (stamped derivative, on demand; the original is untouched)
- `GET /attachments/:id/thumbnail` (cached 400 px)
- `POST /geo/reverse` (60/min)

All of them use the same case access checks as the rest of the API: a reassigned engineer gets 404.

## Configuration
See `backend/.env.example`. The settings cover:
- maps: `MAP_TILE_*`, `MAP_SATELLITE_URL`, `MAP_SATELLITE_ATTRIBUTION`, `MAP_SATELLITE_MAX_ZOOM`, `MAP_LABELS_URL` (place-name overlay drawn over satellite imagery), `MAP_ALLOW_EMBED`;
- the geocoder: `GEOCODER_*`;
- rules: `GPS_*`, `LOCATION_*`;
- reports: `REPORT_STAMPED_PHOTOS`.

Use a self-hosted or contracted tile server and geocoder. With nothing configured:
- maps show markers without tiles;
- addresses stay PENDING, or are entered manually.

Map thumbnails are drawn into stamps/PDFs only when `MAP_ALLOW_EMBED=true`.
When a satellite source is set, the app and stamp mini-maps default to satellite imagery with the labels overlay.
Users can switch between Map and Satellite on interactive maps. The attribution follows whichever layer is shown.

### Stamp layout (GPS-camera style; server and app produce identical text)
1. Place headline (city, state, country), shown only when an address is known.
2. Full address, marked "(address looked up after capture)" if it was resolved later.
3. `Lat … Long … ±N m`.
4. Capture time in IST with GMT offset, and compass heading.
5. Finance company and ticket; 6. Finance reference and photo category.

### Development defaults
The local `backend/.env` points at public OpenStreetMap, Esri World Imagery and Nominatim endpoints for **testing only**.
Their terms limit volume and redistribution. Production must use a licensed or self-hosted provider, and keep `MAP_ALLOW_EMBED=false` unless the provider explicitly allows embedding.
The e2e tests blank all map and geocoder settings, so they never call external services.

