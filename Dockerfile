# syntax=docker/dockerfile:1

# ---- Stage 1: Install deps (incl. native better-sqlite3) & build frontend ----
FROM node:24-bookworm-slim AS builder

WORKDIR /app

# Build toolchain in case better-sqlite3 needs to compile from source on this ABI
RUN apt-get update \
  && apt-get install -y --no-install-recommends python3 make g++ \
  && rm -rf /var/lib/apt/lists/*

COPY package.json package-lock.json ./
RUN npm ci --include=dev

COPY . .
RUN npm run build

# ---- Stage 2: Lean production runtime ----
FROM node:24-bookworm-slim AS runtime

WORKDIR /app

ENV NODE_ENV=production \
    PORT=10000 \
    NGINX_PORT=0 \
    FINANCIA_WORKSPACE_DB_PATH=/app/data/user_workspace.db \
    DATABASE_PATH=/app/data/amfi_nav_master.db

# Copy dependencies and built frontend
COPY --from=builder /app/node_modules ./node_modules
COPY --from=builder /app/dist ./dist

# Copy server runtime & shared TS modules imported directly by Node 24
COPY --from=builder /app/package.json /app/package-lock.json /app/tsconfig.json /app/server.ts ./
COPY --from=builder /app/firebase-applet-config.json /app/amfi_nav_dev.sql ./
COPY --from=builder /app/backend ./backend
COPY --from=builder /app/server ./server
COPY --from=builder /app/frontend ./frontend

# Persistent disk mount point for SQLite databases:
#   - /app/data/financia_terminal_catalog.sqlite (hardcoded to cwd/data)
#   - /app/data/user_workspace.db (FINANCIA_WORKSPACE_DB_PATH)
#   - /app/data/amfi_nav_master.db (DATABASE_PATH)
RUN mkdir -p /app/data

EXPOSE 10000

HEALTHCHECK --interval=30s --timeout=5s --start-period=25s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:' + (process.env.PORT || 10000) + '/api/health').then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))"

CMD ["npm", "start"]
