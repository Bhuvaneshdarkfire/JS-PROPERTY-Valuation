#!/usr/bin/env bash
# Obtains the first Let's Encrypt certificate (webroot challenge) and reloads Nginx.
# Prerequisites: DNS for $DOMAIN points at this server; ports 80/443 open; stack running.
set -euo pipefail
cd "$(dirname "$0")/../.."
set -a; source .env; set +a
: "${DOMAIN:?set DOMAIN in .env}" "${LETSENCRYPT_EMAIL:?set LETSENCRYPT_EMAIL in .env}"
[[ "$DOMAIN" =~ ^[A-Za-z0-9.-]+$ ]] || { echo "DOMAIN looks invalid: $DOMAIN"; exit 1; }

if docker compose exec -T nginx test ! -f "/etc/letsencrypt/live/${DOMAIN}/.self-signed"; then
  echo "A real certificate already exists for ${DOMAIN}; renewal is automatic."
  exit 0
fi

# Certbot refuses to write into a live/ folder it did not create, so move the
# temporary self-signed certificate aside (it stays loaded in Nginx meanwhile).
echo "Moving the temporary self-signed certificate aside…"
docker compose exec -T nginx sh -c "mv /etc/letsencrypt/live/${DOMAIN} /etc/letsencrypt/self-signed-${DOMAIN}-\$(date +%s)"

echo "Requesting a certificate for ${DOMAIN}…"
if ! docker compose run --rm --entrypoint certbot certbot certonly --webroot -w /var/www/certbot \
    -d "${DOMAIN}" --email "${LETSENCRYPT_EMAIL}" --agree-tos --no-eff-email --non-interactive ${CERTBOT_STAGING:+--staging}; then
  echo "Certificate request failed; Nginx will create a new temporary certificate."
  docker compose restart nginx
  exit 1
fi
docker compose exec -T nginx nginx -s reload
echo "Done. HTTPS is now served with the Let's Encrypt certificate."
