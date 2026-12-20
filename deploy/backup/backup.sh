#!/bin/sh
# One backup run: PostgreSQL custom-format dump + uploaded files archive, with
# checksums and retention. Run by the `backup` service daily, or manually:
#   docker compose run --rm --entrypoint /scripts/backup.sh backup
set -eu
: "${PGHOST:?}" "${PGUSER:?}" "${PGDATABASE:?}" "${PGPASSWORD:?}"
RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-14}"
BACKUP_ROOT=/backups
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT="${BACKUP_ROOT}/${STAMP}"
umask 077
mkdir -p "$OUT"

echo "[backup] $STAMP database"
pg_dump --format=custom --compress=6 --no-owner --file="$OUT/db.dump" "$PGDATABASE"
pg_restore --list "$OUT/db.dump" >/dev/null   # verifies the archive is readable

echo "[backup] $STAMP uploads"
tar -C /data -czf "$OUT/uploads.tar.gz" uploads
tar -tzf "$OUT/uploads.tar.gz" >/dev/null

( cd "$OUT" && sha256sum db.dump uploads.tar.gz > SHA256SUMS )
touch "$OUT/.complete"
echo "[backup] $STAMP done: $(du -sh "$OUT" | cut -f1)"

# Retention: remove complete backups older than RETENTION_DAYS, never the newest.
# Only folders whose name is exactly a backup timestamp are considered.
newest="$(ls -1 "$BACKUP_ROOT" | grep -E '^[0-9]{8}T[0-9]{6}Z$' | sort | tail -n 1)"
find "$BACKUP_ROOT" -mindepth 1 -maxdepth 1 -type d -mtime "+${RETENTION_DAYS}" | while read -r path; do
  name="$(basename "$path")"
  echo "$name" | grep -Eq '^[0-9]{8}T[0-9]{6}Z$' || continue
  [ "$name" = "$newest" ] && continue
  [ -f "$BACKUP_ROOT/$name/.complete" ] || continue
  echo "[backup] removing expired $name"
  rm -r -- "${BACKUP_ROOT:?}/${name:?}"
done
