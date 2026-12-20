# DPB Valuation — Backend (NestJS 11 + Prisma 7 + PostgreSQL 17)

## Prerequisites
Node 22+, Docker (for PostgreSQL).

## Local setup
```bash
cd backend
cp .env.example .env            # then set DATABASE_URL and a random JWT_ACCESS_SECRET (openssl rand -base64 48)
docker run -d --name dpb-pg-dev -e POSTGRES_USER=dpb -e POSTGRES_PASSWORD=<pw> -e POSTGRES_DB=dpb_valuation \
  -p 127.0.0.1:55432:5432 postgres:17-alpine
npm ci
npx prisma migrate deploy       # apply migrations
npx prisma generate             # generate the client into src/generated/prisma
npm run seed                    # dev data: admin@dpb.local, engineer1..3@dpb.local (password = SEED_DEFAULT_PASSWORD)
npm run start:dev               # http://localhost:3000/api/v1, docs at /api/docs
```

## Scripts
| Script | Purpose |
|---|---|
| `npm test` | Unit tests (state machine, geometry, file validation, storage, submission rules) |
| `npm run test:e2e` | API tests against a throwaway database created and dropped per run (needs `DATABASE_URL` pointing at a server where the user may `CREATE DATABASE`) |
| `npm run build && npm start` | Production build/run |
| `npx prisma migrate dev --name <change>` | Create a new migration after editing `prisma/schema.prisma` |

## Structure
See `../docs/architecture.md`. Every case-scoped write goes through `CaseAccessService` (org + assignee + status checks). Workflow rules live only in `src/cases/case-status.machine.ts`. Form option lists live in `src/config/form-definitions.ts`, and submission requirements in `src/cases/submission.rules.ts`; update both once the client's valuation format is confirmed.

## Storage
`STORAGE_DRIVER=local` writes to `UPLOAD_DIR` (mount a persistent volume in production). To add S3-compatible storage, implement `StorageProvider` (`src/storage/storage.provider.ts`) and select it in `storage.module.ts`.

## Reports
`POST /cases/:id/reports` (admin) renders a PDF with pdfmake from the stored case data. Before submission it returns 409. A report generated before approval is a watermarked draft; one generated after approval is final. Every generation is a new immutable version, stored privately with a SHA-256 checksum.

Engineers can list and download final versions of their own cases only. Missing values print as "—", and figures are never estimated. Images that cannot be decoded are left out instead of failing the report.

## Production bootstrap
`node dist/cli/bootstrap.js` creates the roles, the organization and the first administrator from `BOOTSTRAP_*` variables. It is idempotent and never overwrites an existing user. See [docs/deployment.md](../docs/deployment.md).
