#!/bin/sh
# Runs backup.sh every day at BACKUP_HOUR (UTC). Failures are logged and retried the next day.
set -u
HOUR="${BACKUP_HOUR:-20}"   # 20:00 UTC = 01:30 IST
while :; do
  now=$(date -u +%s)
  today=$(date -u +%Y-%m-%d)
  # BusyBox date (alpine) needs -D for the input format.
  next=$(date -u -D '%Y-%m-%d %H:%M:%S' -d "${today} ${HOUR}:00:00" +%s 2>/dev/null || date -u -d "${today} ${HOUR}:00:00" +%s)
  [ "$next" -le "$now" ] && next=$((next + 86400))
  echo "[schedule] next backup in $(( (next - now) / 60 )) minutes (${HOUR}:00 UTC)"
  sleep $((next - now))
  /scripts/backup.sh || echo "[schedule] BACKUP FAILED (exit $?)"
done
