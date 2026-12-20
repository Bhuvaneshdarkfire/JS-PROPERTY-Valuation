#!/usr/bin/env bash
# Runs the Flutter ↔ API integration test against a throwaway database.
# Requires: backend/.env with DATABASE_URL pointing at a dev PostgreSQL where the
# user may CREATE DATABASE; backend built (npm run build).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/backend"
set -a; source .env; set +a

DB="dpb_mobile_it_$(date +%s)"
BASE_URL="$DATABASE_URL"
IT_URL="$(node -e 'const u=new URL(process.argv[1]);u.pathname="/"+process.argv[2];console.log(u.toString())' "$BASE_URL" "$DB")"
UPLOADS="$(mktemp -d)"
PORT="${IT_PORT:-3998}"

cleanup() {
  cd "$ROOT/backend"
  [[ -n "${API_PID:-}" ]] && kill "$API_PID" 2>/dev/null || true
  node -e 'const {Client}=require("pg");(async()=>{const c=new Client({connectionString:process.argv[1]});await c.connect();await c.query(`DROP DATABASE IF EXISTS "${process.argv[2]}" WITH (FORCE)`);await c.end()})()' "$BASE_URL" "$DB" || true
  rm -rf "$UPLOADS"
}
trap cleanup EXIT

node -e 'const {Client}=require("pg");(async()=>{const c=new Client({connectionString:process.argv[1]});await c.connect();await c.query(`CREATE DATABASE "${process.argv[2]}"`);await c.end()})()' "$BASE_URL" "$DB"
DATABASE_URL="$IT_URL" npx prisma migrate deploy >/dev/null
DATABASE_URL="$IT_URL" NODE_ENV=development npx ts-node prisma/seed.ts >/dev/null

DATABASE_URL="$IT_URL" UPLOAD_DIR="$UPLOADS" PORT="$PORT" NODE_ENV=test node dist/main.js > "$UPLOADS/api.log" 2>&1 &
API_PID=$!
for _ in $(seq 1 30); do curl -sf "http://localhost:$PORT/api/v1/health" >/dev/null && break; sleep 1; done

cd "$ROOT/mobile"
DPB_API_URL="http://localhost:$PORT/api/v1" flutter test integration/sync_api_test.dart
