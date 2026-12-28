# Motoros Konvoj backend – Docker image (felhős / VPS kitelepítéshez).
# Build:  docker build -t moto-konvoj-api .
# Futtatás: docker run -p 3000:3000 --env-file .env moto-konvoj-api
FROM node:20-alpine

ENV NODE_ENV=production

WORKDIR /app

# Először csak a függőségek (jobb layer-cache).
COPY package.json package-lock.json ./
RUN npm ci --omit=dev

# Forráskód, migrációk és az OpenAPI leírás (a /api/docs és /openapi.yaml kiszolgálásához).
COPY src ./src
COPY migrations ./migrations
COPY openapi.yaml ./
COPY docker-entrypoint.sh ./

# Nem root felhasználóval fut (a node:alpine image-ben van "node" user).
USER node

EXPOSE 3000

# Az entrypoint indulás előtt lefuttatja a migrációkat (idempotens), majd
# elindítja az API-t (RUN_MIGRATIONS=false esetén migráció nélkül).
CMD ["sh", "docker-entrypoint.sh"]
