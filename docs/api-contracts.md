# API contracts (v1)

Base URL: `https://<domain>/api/v1`. Interactive docs: `/api/docs` in development (disabled in production; Nginx also blocks the path). The full machine-readable spec is in [`openapi.json`](openapi.json), exported from the running API.

## Conventions

- **Auth:** `Authorization: Bearer <accessToken>` on every route except `auth/login|refresh|logout|forgot-password|reset-password` and `health`.
- **Pagination:** `?page=1&limit=20` (max 100) → `{ data: [...], meta: { page, limit, total, totalPages } }`.
- **Filters (cases):** `status=ASSIGNED,IN_PROGRESS`, `search`, `location`, `assignedFrom`, `assignedTo` (ISO dates), `priority`, `assignedToId` (admin), `sort`, `order`.
- **Errors:** always
  ```json
  { "statusCode": 409, "code": "VERSION_CONFLICT", "message": "...", "details": {...}, "path": "/api/v1/...", "timestamp": "..." }
  ```
  Common codes: `VALIDATION_ERROR` (400, `details` = messages), `UNAUTHORIZED` (401), `FORBIDDEN` (403), `NOT_FOUND` (404; also returned for cases outside the caller's scope), `VERSION_CONFLICT` (409, `details.server` = current record), `INVALID_TRANSITION` / `CASE_LOCKED` (409), `INCOMPLETE_CASE` (422, `details` = missing items), `INVALID_FILE` (422), `ACCOUNT_LOCKED` / `TOO_MANY_REQUESTS` (429), `DUPLICATE` (409).
- **Optimistic concurrency:** `PUT` on property/inspection/valuation and `PATCH` on measurements/drawings require `baseVersion` (`0` = create). Responses include the new `version`.
- **Idempotency:** creates accept a client UUID `clientId`; sync operations carry `opId`.
- **Numbers:** decimal columns (areas, money, coordinates) are serialized as strings to keep precision.
- **Rate limits:** 120 req/min per IP by default; login 10/min; forgot-password 5 per 15 min.

## Workflow actions

`POST /cases/:id/transitions` `{ action, comment?, expectedVersion? }`

| action | from | to | role | comment |
|---|---|---|---|---|
| start | ASSIGNED | IN_PROGRESS | ENGINEER | – (also automatic on first edit) |
| submit | IN_PROGRESS | SUBMITTED | ENGINEER | – (runs submission checklist) |
| start_review | SUBMITTED, RESUBMITTED | UNDER_REVIEW | ADMIN | – |
| approve | UNDER_REVIEW | APPROVED | ADMIN | – |
| request_correction | UNDER_REVIEW | CORRECTION_REQUIRED | ADMIN | required |
| reject | UNDER_REVIEW | REJECTED | ADMIN | required |
| resubmit | CORRECTION_REQUIRED | RESUBMITTED | ENGINEER | – (runs checklist) |
| cancel | NEW, ASSIGNED, IN_PROGRESS | CANCELLED | ADMIN | required |

Assignment uses `POST /cases/:id/assign { engineerId, comment? }`.

## Offline sync

`GET /sync/pull` → `{ serverTime, activeCaseIds, cases: [full case detail] }`

`POST /sync/push { operations: [{ opId, entity, action, caseId, entityId?, data }] }` → `{ results: [...] }`, one per operation, in order:

- `applied` / `duplicate` → `{ entityId, version, record? }`
- `conflict` → `{ server }`: show both copies and let the engineer resolve, then re-push with the server's `version` as `baseVersion`
- `error` → `{ code, message, details }`

Entities/actions: `property|inspection|valuation : upsert`, `measurement|drawing : create|update|delete`. Attachments upload directly (multipart, idempotent by `clientId`).

## Endpoints

90 operations, generated from the running API by `scripts/export-openapi.sh`.

| Method | Path | Tag |
|---|---|---|
| GET | `/api/v1/health` | Health |
| GET | `/api/v1/notifications` | Notifications |
| POST | `/api/v1/notifications/read-all` | Notifications |
| POST | `/api/v1/notifications/{id}/read` | Notifications |
| POST | `/api/v1/auth/login` | Auth |
| POST | `/api/v1/auth/refresh` | Auth |
| POST | `/api/v1/auth/logout` | Auth |
| POST | `/api/v1/auth/forgot-password` | Auth |
| POST | `/api/v1/auth/reset-password` | Auth |
| GET | `/api/v1/auth/me` | Auth |
| POST | `/api/v1/auth/change-password` | Auth |
| GET | `/api/v1/users` | Users |
| POST | `/api/v1/users/admins` | Users |
| PATCH | `/api/v1/users/me` | Users |
| PATCH | `/api/v1/users/{id}/active` | Users |
| GET | `/api/v1/engineers` | Engineers |
| POST | `/api/v1/engineers` | Engineers |
| GET | `/api/v1/engineers/{id}` | Engineers |
| PATCH | `/api/v1/engineers/{id}` | Engineers |
| POST | `/api/v1/engineers/{id}/password` | Engineers |
| GET | `/api/v1/cases` | Cases |
| POST | `/api/v1/cases` | Cases |
| GET | `/api/v1/cases/{id}` | Cases |
| PATCH | `/api/v1/cases/{id}` | Cases |
| POST | `/api/v1/cases/{id}/assign` | Cases |
| POST | `/api/v1/cases/{id}/transitions` | Cases |
| GET | `/api/v1/cases/{id}/submission-check` | Cases |
| GET | `/api/v1/cases/{id}/history` | Cases |
| POST | `/api/v1/cases/{id}/review-comments` | Cases |
| POST | `/api/v1/cases/{id}/review-comments/{commentId}/resolve` | Cases |
| GET | `/api/v1/cases/{caseId}/property` | Property details |
| PUT | `/api/v1/cases/{caseId}/property` | Property details |
| GET | `/api/v1/cases/{caseId}/inspection` | Inspections |
| PUT | `/api/v1/cases/{caseId}/inspection` | Inspections |
| GET | `/api/v1/cases/{caseId}/valuation` | Valuation details |
| PUT | `/api/v1/cases/{caseId}/valuation` | Valuation details |
| GET | `/api/v1/cases/{caseId}/measurements` | Measurements |
| POST | `/api/v1/cases/{caseId}/measurements` | Measurements |
| PATCH | `/api/v1/cases/{caseId}/measurements/{id}` | Measurements |
| DELETE | `/api/v1/cases/{caseId}/measurements/{id}` | Measurements |
| GET | `/api/v1/cases/{caseId}/drawings` | Drawings |
| POST | `/api/v1/cases/{caseId}/drawings` | Drawings |
| GET | `/api/v1/cases/{caseId}/drawings/{id}` | Drawings |
| PATCH | `/api/v1/cases/{caseId}/drawings/{id}` | Drawings |
| DELETE | `/api/v1/cases/{caseId}/drawings/{id}` | Drawings |
| GET | `/api/v1/cases/{caseId}/attachments` | Attachments |
| POST | `/api/v1/cases/{caseId}/attachments` | Attachments |
| PATCH | `/api/v1/cases/{caseId}/attachments/bulk` | Attachments |
| POST | `/api/v1/cases/{caseId}/attachments/bulk-delete` | Attachments |
| POST | `/api/v1/cases/{caseId}/attachments/reorder` | Attachments |
| PATCH | `/api/v1/attachments/{id}` | Attachments |
| DELETE | `/api/v1/attachments/{id}` | Attachments |
| GET | `/api/v1/attachments/{id}/content` | Attachments |
| GET | `/api/v1/sync/pull` | Offline sync |
| POST | `/api/v1/sync/push` | Offline sync |
| GET | `/api/v1/dashboard/summary` | Dashboard |
| GET | `/api/v1/config/form-definitions` | Config |
| GET | `/api/v1/cases/{caseId}/reports` | Reports |
| POST | `/api/v1/cases/{caseId}/reports` | Reports |
| GET | `/api/v1/reports/versions/{id}/content` | Reports |
| GET | `/api/v1/organization` | Organization |
| PATCH | `/api/v1/organization` | Organization |
| POST | `/api/v1/organization/logo` | Organization |
| GET | `/api/v1/organization/logo` | Organization |
| GET | `/api/v1/audit-logs` | Organization |
| GET | `/api/v1/finance-companies` | Finance companies |
| POST | `/api/v1/finance-companies` | Finance companies |
| GET | `/api/v1/finance-companies/options` | Finance companies |
| GET | `/api/v1/finance-companies/suggest-prefix` | Finance companies |
| GET | `/api/v1/finance-companies/{id}` | Finance companies |
| PATCH | `/api/v1/finance-companies/{id}` | Finance companies |
| PUT | `/api/v1/finance-companies/{id}/engineers` | Finance companies |
| GET | `/api/v1/finance-companies/{id}/eligible-engineers` | Finance companies |
| GET | `/api/v1/photo-requirements` | Photo requirements |
| POST | `/api/v1/photo-requirements` | Photo requirements |
| PATCH | `/api/v1/photo-requirements/{id}` | Photo requirements |
| GET | `/api/v1/case-types` | Case types |
| POST | `/api/v1/case-types` | Case types |
| GET | `/api/v1/case-types/{id}` | Case types |
| PATCH | `/api/v1/case-types/{id}` | Case types |
| DELETE | `/api/v1/case-types/{id}` | Case types |
| GET | `/api/v1/cases/{caseId}/locations` | Locations |
| POST | `/api/v1/cases/{caseId}/locations` | Locations |
| PATCH | `/api/v1/locations/{id}/address` | Locations |
| PATCH | `/api/v1/locations/{id}/detected-address` | Locations |
| PATCH | `/api/v1/locations/{id}/explanation` | Locations |
| PATCH | `/api/v1/locations/{id}/review` | Locations |
| GET | `/api/v1/attachments/{id}/stamped` | Locations |
| GET | `/api/v1/attachments/{id}/thumbnail` | Locations |
| POST | `/api/v1/geo/reverse` | Geo |
