#!/usr/bin/env bash
# Regenerates docs/openapi.json and the endpoint table in docs/api-contracts.md
# from the running code. Uses backend/.env (development database) and a spare port.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PORT="${OPENAPI_PORT:-3996}"
cd "$ROOT/backend"
npm run build >/dev/null
PORT="$PORT" NODE_ENV=development node dist/main.js >/dev/null 2>&1 &
API_PID=$!
trap 'kill "$API_PID" 2>/dev/null || true' EXIT
for _ in $(seq 1 30); do curl -sf "http://localhost:$PORT/api/v1/health" >/dev/null && break; sleep 1; done
curl -sf "http://localhost:$PORT/api/docs-json" -o "$ROOT/docs/openapi.json"

node - "$ROOT/docs/openapi.json" "$ROOT/docs/api-contracts.md" <<'NODE'
const fs = require('fs');
const [specPath, mdPath] = process.argv.slice(2);
const spec = JSON.parse(fs.readFileSync(specPath, 'utf8'));
const rows = [];
for (const [path, ops] of Object.entries(spec.paths))
  for (const [method, op] of Object.entries(ops))
    rows.push(`| ${method.toUpperCase()} | \`${path}\` | ${(op.tags ?? ['—'])[0]} |`);
const md = fs.readFileSync(mdPath, 'utf8');
const head = md.slice(0, md.indexOf('## Endpoints'));
fs.writeFileSync(mdPath, `${head}## Endpoints\n\n${rows.length} operations, generated from the running API by \`scripts/export-openapi.sh\`.\n\n| Method | Path | Tag |\n|---|---|---|\n${rows.join('\n')}\n`);
console.log(`${rows.length} operations written`);
NODE
