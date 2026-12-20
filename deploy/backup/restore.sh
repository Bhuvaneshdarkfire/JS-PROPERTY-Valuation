#!/bin/sh
# Restores a backup created by backup.sh. DESTRUCTIVE: replaces the database
# contents and all uploaded files. Stop the API first:
#   docker compose stop api
#   docker compose run --rm -e RESTORE_CONFIRM=yes --entrypoint /scripts/restore.sh backup 20261219T200000Z
#   docker compose start api
set -eu
STAMP="${1:?usage: restore.sh <backup-folder-name>}"
echo "$STAMP" | grep -Eq '^[0-9]{8}T[0-9]{6}Z$' || { echo "restore: invalid backup name '$STAMP'"; exit 1; }
DIR="/backups/${STAMP}"
[ -f "$DIR/.complete" ] || { echo "restore: $DIR is not a complete backup"; exit 1; }
( cd "$DIR" && sha256sum -c SHA256SUMS )

if [ "${RESTORE_CONFIRM:-}" != "yes" ]; then
  echo "restore: this will overwrite database '${PGDATABASE}' and all uploaded files."
  echo "restore: re-run with -e RESTORE_CONFIRM=yes to proceed."
  exit 2
fi

echo "[restore] database"
pg_restore --clean --if-exists --no-owner --single-transaction --dbname="$PGDATABASE" "$DIR/db.dump"

echo "[restore] uploads"
find /data/uploads -mindepth 1 -delete
tar -C /data -xzf "$DIR/uploads.tar.gz"
echo "[restore] done"
