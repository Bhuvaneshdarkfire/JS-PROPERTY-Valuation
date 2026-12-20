# Architecture — DPB Property Valuation Platform

## Repository layout

```
backend/    NestJS 11 + Prisma 7 REST API (TypeScript)
mobile/     Flutter field-engineer app (Riverpod, GoRouter, Dio, sqflite)     [Phase 3]
web/        React + Vite + Tailwind admin app (TanStack Query)               [Phase 5]
nginx/      Reverse proxy + TLS config                                        [Phase 6]
deploy/     Docker Compose, backup/restore scripts, VPS guide                 [Phase 6]
docs/       Architecture, API contracts, drawing format, guides
data/       Local dev volumes (git-ignored): uploads/
```

Production layout on the VPS: `/opt/property-valuation/{backend,frontend,data/postgres,data/uploads,backups,nginx,docker-compose.yml,.env}`.

## Backend modules (`backend/src`)

| Module | Responsibility |
|---|---|
| `auth` | Login, refresh-token rotation (reuse detection), logout, forgot/reset/change password, account lockout |
| `users`, `engineers` | Admin accounts, engineer accounts + profiles + workload |
| `cases` | Case CRUD, assignment, workflow state machine, review comments, submission checklist, `CaseAccessService` (all case-scoped authorization) |
| `property`, `inspections`, `valuations` | Versioned singleton records per case |
| `measurements`, `drawings` | Versioned collections; drawing JSON validation + area computation |
| `attachments` | Upload (magic-byte validation, random keys), authorized streaming, soft delete |
| `storage` | `StorageProvider` interface → `LocalStorageProvider` (S3 provider can be added later) |
| `sync` | Offline push (idempotent by `opId`, per-op conflicts) and pull (active-case snapshot) |
| `notifications`, `dashboard`, `config`, `health`, `audit`, `mail` | Supporting services |

Cross-cutting: global `ThrottlerGuard → JwtAuthGuard → RolesGuard`, `ValidationPipe` (whitelist + forbid unknown), `AllExceptionsFilter` (uniform error envelope), Helmet, CORS allow-list, URI versioning (`/api/v1`).

## Security model

- **Authentication:** short-lived HS256 JWT access token (15 min) + opaque refresh token (30 days, stored as SHA-256 hash). Every refresh rotates the token; presenting a rotated token revokes the whole family.
- **Authorization:** enforced server-side. `@Roles()` for role checks; `CaseAccessService` scopes every case resource to the user's organization and, for engineers, to cases assigned to them (others get 404). Engineers can write only while a case is `ASSIGNED`, `IN_PROGRESS` or `CORRECTION_REQUIRED`.
- **Passwords:** argon2id; 5 failures → 15 min lock; reset tokens are single-use, hashed, 30-min TTL; reset/change revokes all sessions.
- **Files:** type detected from content, not client headers; random server-generated keys; path traversal rejected in the storage layer; served only via authenticated `GET /attachments/:id/content` with `nosniff` + sandbox CSP.
- **Audit:** `audit_logs` rows for logins, workflow transitions, edits, uploads, account changes.

## Case lifecycle

```
NEW ─assign→ ASSIGNED ─start/first edit→ IN_PROGRESS ─submit→ SUBMITTED ─start_review→ UNDER_REVIEW ─approve→ APPROVED
                                                                        UNDER_REVIEW ─request_correction→ CORRECTION_REQUIRED ─resubmit→ RESUBMITTED ─start_review→ UNDER_REVIEW
                                                                        UNDER_REVIEW ─reject→ REJECTED
NEW/ASSIGNED/IN_PROGRESS ─cancel→ CANCELLED
```

Defined once in `backend/src/cases/case-status.machine.ts`. Every transition writes `status_history` (from, to, user, comment, time) inside the same transaction as the status change, with optimistic `version` checks.

## Offline & concurrency

- Rows edited offline carry a `version`. Writes send `baseVersion`; a mismatch returns `409 VERSION_CONFLICT` with the server copy so the app can ask the engineer to resolve it manually.
- Creates carry a client UUID (`clientId`) and sync operations an `opId`; replays return the original result instead of creating duplicates.

## Database

PostgreSQL 17, Prisma migrations in `backend/prisma/migrations`. 18 core tables + `password_reset_tokens` + `sync_operations`. UUID keys, FK constraints, `organization_id` on all tenant data, indexes on common filters (org+status, assignee+status, case+created). Decimal columns for money/measurements; JSON (`jsonb`) only for drawings, floor details, document references and client-specific `extra` fields.

## Valuation integrity

The system never generates valuation figures. Values in `valuation_details` are entered by people. The only derived numbers are areas from manually entered dimensions (length × width) or drawings with a validated scale, manual area or fully measured triangles (see `docs/drawing-format.md`).
