# JS Property Valuation Platform

Monorepo: `backend/` (NestJS API), `mobile/` (Flutter engineer app), `web/` (React admin), `deploy/` + `docker-compose.yml` (single Linux VPS), `docs/`.

Start here: [docs/architecture.md](docs/architecture.md) · [docs/api-contracts.md](docs/api-contracts.md) · [docs/drawing-format.md](docs/drawing-format.md) · [docs/deployment.md](docs/deployment.md) · [backend/README.md](backend/README.md) · [mobile/README.md](mobile/README.md) · [web/README.md](web/README.md)

| Phase | Scope | Status |
|---|---|---|
| 0 | Design docs, schema, API contracts | Done |
| 1 | Backend foundation: auth, RBAC, cases, workflow, storage | Done, tested |
| 2 | Backend inspection modules, attachments, sync, dashboard | Done, tested |
| 3 | Flutter mobile app (engineer workflow, offline sync, drawing editor) | Done, tested (no on-device UI run yet) |
| 4 | PDF reports (versioned drafts/finals, drawings, photos) | Done, tested |
| 5 | React admin web app | Done, tested (unit + browser run against live API) |
| 6 | Docker Compose, Nginx/HTTPS, backups/restore | Done, tested locally (real Let's Encrypt and SMTP need the production domain) |

## Feature docs
- `docs/location.md`: GPS camera, location records, verification, geocoder and map configuration
- `docs/drawing-format.md`: drawing JSON (schemaVersion 2)
- `docs/api-contracts.md`, `docs/openapi.json`: endpoints (regenerate with `scripts/export-openapi.sh`)
- The photo, material and symbol catalogue lives in `backend/src/catalog/catalog.ts` and is exported to `mobile/assets/catalog/catalog.json`.

Maps and reverse geocoding are disabled until `MAP_TILE_URL` / `GEOCODER_URL` are set (see `backend/.env.example`). Do not use the public OSM tile or Nominatim servers for production traffic.
