# DPB Valuation — Admin web app

React 19 + TypeScript + Vite + Tailwind CSS 4 + TanStack Query + React Router. For administrators only; engineer accounts are refused at sign-in.

## Develop
```bash
cd web
npm install
npm run dev            # http://localhost:5173, proxies /api to http://localhost:3000
# other API: VITE_DEV_API_PROXY=http://localhost:3997 npm run dev
```
Sign in with a seeded admin (`admin@dpb.local`, the backend's `SEED_DEFAULT_PASSWORD`).

## Check and build
```bash
npm run typecheck && npm test && npm run build     # output: dist/
```
In production, `deploy/nginx/Dockerfile` builds this app and serves it from the same origin as the API. The bundle contains no secrets; its only setting is `VITE_API_BASE_URL` (default `/api/v1`).

## Screens
- **Dashboard:** counts by status, 30-day activity, engineer workload.
- **Cases:** search, filters by status, engineer, location, priority and date, sorting, pagination. Create and edit cases, assign or reassign them.
- **Case detail:**
  - Data tabs: overview with a completeness check, site inspection, measurements, drawings (read-only SVG), photos (with viewer and GPS), documents, valuation figures exactly as entered.
  - Review tab: review comments and status history.
  - Reports tab: generate draft or final reports, view and download them.
  - Workflow actions (start review, approve, request correction, reject, cancel) send the case version, so concurrent edits are detected.
- **Engineers:** create, edit, activate or deactivate, set password.
- **Users:** all accounts; add administrators.
- **Notifications**, **Audit log**, **Settings** (organization branding, logo, report disclaimer, own profile, password).

## Security notes
- The access token is held in memory only. The refresh token is in `sessionStorage`, so a reload keeps the session; it is cleared when the tab closes and rotated on every refresh. Concurrent 401s share one refresh.
- Private files (photos, documents, reports, logo) are fetched with the bearer token and shown through `blob:` URLs. They are never public links.
- Permissions are enforced by the API. Hiding buttons in this app is only a convenience.
