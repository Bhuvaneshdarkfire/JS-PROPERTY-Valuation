#!/bin/sh
# Nginx cannot start without a certificate. Until Let's Encrypt has issued one,
# use a short-lived self-signed certificate (marked so init-letsencrypt.sh may replace it).
set -eu
dir="/etc/letsencrypt/live/${DOMAIN}"
if [ ! -s "$dir/fullchain.pem" ] || [ ! -s "$dir/privkey.pem" ]; then
  echo "ensure-cert: no certificate for ${DOMAIN}; creating a temporary self-signed one"
  mkdir -p "$dir"
  openssl req -x509 -nodes -newkey rsa:2048 -days 7 -subj "/CN=${DOMAIN}" \
    -keyout "$dir/privkey.pem" -out "$dir/fullchain.pem" >/dev/null 2>&1
  touch "$dir/.self-signed"
fi
