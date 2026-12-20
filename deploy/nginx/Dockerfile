# syntax=docker/dockerfile:1
# Builds the React admin app and serves it with the reverse proxy.
FROM node:22-bookworm-slim AS web
WORKDIR /web
COPY web/package.json web/package-lock.json ./
RUN npm ci
COPY web/ ./
# Same-origin API: the browser calls /api/v1 on this host, so no CORS or secrets are needed in the bundle.
ENV VITE_API_BASE_URL=/api/v1
RUN npm run build

FROM nginx:1.29-alpine
RUN apk add --no-cache openssl
COPY deploy/nginx/templates/ /etc/nginx/templates/
COPY deploy/nginx/snippets/ /etc/nginx/snippets/
COPY deploy/nginx/40-ensure-cert.sh deploy/nginx/50-reload-loop.sh /docker-entrypoint.d/
RUN chmod 755 /docker-entrypoint.d/40-ensure-cert.sh /docker-entrypoint.d/50-reload-loop.sh
COPY --from=web /web/dist /usr/share/nginx/html
RUN rm -f /etc/nginx/conf.d/default.conf
