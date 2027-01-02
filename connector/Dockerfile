FROM docker.io/library/node:24-bookworm-slim AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --include=dev --no-audit --no-fund
COPY src/ src/
COPY selfhost/entrypoint.js selfhost/
RUN npm run build:selfhost

FROM docker.io/library/node:24-bookworm-slim
WORKDIR /app
ENV NODE_ENV=production MBG_BIND=0.0.0.0 MBG_DATA_DIR=/app/data
RUN mkdir /app/data && chown node:node /app/data && chmod 700 /app/data
COPY --from=build /app/dist/selfhost.js ./dist/
COPY src/shares.js src/google-config.js ./src/
COPY package.json schema.sql ./
COPY selfhost/ selfhost/
USER node
EXPOSE 8787
CMD ["node", "selfhost/start.js"]
