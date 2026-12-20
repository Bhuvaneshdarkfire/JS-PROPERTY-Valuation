# Deployment: single Linux VPS with Docker Compose

```
Internet ──443/80──▶ nginx (TLS, admin web app, /api proxy, rate limits)
                       │  edge network
                       ▼
                      api (NestJS, migrations on start, non-root) ──▶ uploads volume
                       │  db network (internal: no internet, no published port)
                       ▼
                      db (PostgreSQL 17) ◀── backup (daily pg_dump + uploads archive)
certbot (renews Let's Encrypt certificates every 12 h, webroot challenge)
```

Only Nginx publishes ports. PostgreSQL is never reachable from outside, and the db network has no route to the internet. All files (photos, documents, reports, logo) stay on the server in the `uploads` volume. They are served only through the API, which checks permissions.

## 1. Server preparation
- Ubuntu 24.04 LTS (or similar) with 2 vCPU, 4 GB RAM and 40 GB+ SSD. Size the disk for photos plus backups.
- Install Docker Engine and the Compose plugin: https://docs.docker.com/engine/install/
- Firewall: allow only 22, 80 and 443.
  ```bash
  ufw allow OpenSSH && ufw allow 80/tcp && ufw allow 443/tcp && ufw enable
  ```
  Docker-published ports bypass ufw. That is why the stack publishes nothing except Nginx's 80 and 443.
- Create a DNS A (and AAAA) record for the domain pointing at the server.
- Enable unattended security upgrades, and use SSH keys only (`PasswordAuthentication no`).

## 2. Configure
```bash
git clone <repo> /opt/dpb && cd /opt/dpb
cp deploy/.env.example .env && chmod 600 .env
# Fill in DOMAIN, LETSENCRYPT_EMAIL, POSTGRES_PASSWORD, JWT_ACCESS_SECRET,
# SMTP_* and BOOTSTRAP_*. Generate secrets with: openssl rand -hex 32
```
Quote values that contain spaces or `< >`. Compose refuses to start if `POSTGRES_PASSWORD`, `JWT_ACCESS_SECRET` or `DOMAIN` are missing.

## 3. Start
```bash
docker compose build
docker compose up -d
docker compose ps                     # db/api/nginx should become healthy
```
Database migrations run automatically every time the API starts (`prisma migrate deploy`).

Until a real certificate exists, Nginx serves a temporary self-signed one (valid for 7 days, regenerated on restart).

## 4. HTTPS certificate (once)
```bash
deploy/scripts/init-letsencrypt.sh             # add CERTBOT_STAGING=1 to test first
```
After this, the `certbot` service renews certificates automatically, and Nginx reloads every 6 hours to pick them up.

## 5. First administrator (once)
```bash
docker compose run --rm api node dist/cli/bootstrap.js
```
This creates the roles, the organization and the administrator from the `BOOTSTRAP_*` values. It never overwrites an existing user, and no demo data is created (the development seed refuses to run in production).

Afterwards:
1. Delete `BOOTSTRAP_ADMIN_PASSWORD` from `.env`.
2. Sign in at `https://<DOMAIN>`.
3. Change the password, then set the organization details, logo and report disclaimer under **Settings**.

## 6. Mobile app for production
```bash
cd mobile
flutter build apk --release --split-per-abi --dart-define=API_BASE_URL=https://<DOMAIN>/api/v1
```
Configure release signing first (see [mobile/README.md](../mobile/README.md)). The release app allows HTTPS only.

## 7. Backups
- The `backup` service runs daily at `BACKUP_HOUR` (UTC; the default 20:00 is 01:30 IST). Each run writes `BACKUP_DIR/<timestamp>/` containing:
  - `db.dump` (pg_dump custom format, verified with `pg_restore --list`)
  - `uploads.tar.gz`
  - `SHA256SUMS`
- Backups older than `BACKUP_RETENTION_DAYS` are deleted, but never the newest one.
- Backup folders are readable by root only, because they contain all client data.
- Run a backup now:
  ```bash
  docker compose run --rm --entrypoint /scripts/backup.sh backup
  ```
- **Off-site copy is required.** A backup on the same disk does not survive the loss of the VPS. Copy `BACKUP_DIR` daily to separate storage, for example with a root cron job using `rsync` or `rclone` to another server or to encrypted object storage. The off-site target is still to be confirmed with the client.

### Restore
This is destructive: it replaces the database and all uploaded files with the backup's contents.
```bash
docker compose stop api
docker compose run --rm -e RESTORE_CONFIRM=yes --entrypoint /scripts/restore.sh backup <timestamp>
docker compose start api
```
`restore.sh` verifies the checksums first, and refuses to run without `RESTORE_CONFIRM=yes`.

Test a restore on a scratch server at least once a quarter.

## 8. Updates
```bash
git pull
docker compose build
docker compose up -d        # API applies new migrations on start
docker image prune -f
```
Take a manual backup before upgrades that include database migrations. Migrations are forward-only, so a rollback means restoring the backup.

## 9. Operations
- **Logs:** `docker compose logs -f api nginx`. Logs are JSON files, rotated at 10 MB × 5 per container.
- **Health:** `https://<DOMAIN>/api/v1/health` returns `{"status":"ok","database":"up"}`. Point an uptime monitor at it.
- **Audit trail:** the admin portal's **Audit log** page records sign-ins, workflow changes, uploads, report generation and downloads, and settings changes.
- **Sessions:** deactivating a user, or setting their password, revokes all of their sessions.
- **Disk:** watch the `uploads` volume and `BACKUP_DIR`, for example with `docker system df -v` and `du -sh backups`.
- **Moving files to S3 later:** implement `StorageProvider` for S3, set `STORAGE_DRIVER`, and copy the `uploads` volume. Callers don't change.

## Verified locally (2026-12-19)
The full stack was run with `DOMAIN=localhost` on ports 8080/8443, and these checks passed:
- **Startup:** all services became healthy, and migrations were applied.
- **Bootstrap:** the first administrator was created; a second run changed nothing.
- **HTTPS and headers:** HTTP redirects to HTTPS; HSTS, CSP and X-Frame-Options headers are present; `/api/docs` returns 404.
- **Admin app:** the SPA deep links work, and the app ran under the CSP with no violations.
- **Accounts:** demo accounts don't exist; the API runs as non-root.
- **Uploads:** an upload through Nginx was stored in the volume; a 25 MB upload was rejected with 413.
- **Rate limit:** login returned 429 after the burst.
- **Database:** no published port, and no internet route from the db container.
- **Backup and restore:** a manual backup was verified; restore refused without confirmation; with confirmation it brought back the database and the files.

Not verified locally: a real Let's Encrypt certificate (it needs a public domain) and SMTP delivery.
