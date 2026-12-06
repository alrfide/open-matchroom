# OpenMatchroom — single-container free deployment (backend + frontend in one image).
#
# Build context: the PROJECT ROOT (the folder containing backend/ and frontend/).
#   docker build -f deploy-free/Dockerfile -t open-matchroom .
#
# Topology inside the container:
#   gunicorn (Django API)  127.0.0.1:8000   internal only
#   next start (frontend)  0.0.0.0:$PORT    public (default 8080)
# The frontend rewrites /api/* and /media/* to the backend server-side
# (INTERNAL_API_URL is baked into the Next build, so it is set at build time).

# ---------------------------------------------------------------------------
# Stage 1 — Django backend dependencies (uv, Python 3.14; mirrors the project's
# own backend/compose/production/django/Dockerfile)
# ---------------------------------------------------------------------------
FROM ghcr.io/astral-sh/uv:python3.14-bookworm-slim AS backend-build

ENV UV_COMPILE_BYTECODE=1 UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=0

WORKDIR /app/backend

RUN apt-get update && apt-get install --no-install-recommends -y \
      build-essential \
      libpq-dev \
    && rm -rf /var/lib/apt/lists/*

# Install dependencies first (cached unless the lockfile changes).
RUN --mount=type=cache,target=/root/.cache/uv \
    --mount=type=bind,source=backend/pyproject.toml,target=pyproject.toml \
    --mount=type=bind,source=backend/uv.lock,target=uv.lock \
    uv sync --locked --no-install-project --no-dev

COPY backend/ ./

RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --locked --no-dev

# ---------------------------------------------------------------------------
# Stage 2 — Next.js frontend build.
# IMPORTANT: `next build --webpack`, NOT the default Turbopack build — the
# webpack loader fetches the Google Fonts at build time; in restricted
# networks the Turbopack path fails on those font modules.
# ---------------------------------------------------------------------------
FROM node:22-bookworm-slim AS frontend-build

ENV PNPM_HOME="/pnpm"
ENV PATH="$PNPM_HOME:$PATH"
ENV NEXT_TELEMETRY_DISABLED=1
# Rewrites are resolved from next.config.ts at build time: bake the in-container
# backend address in so the built frontend proxies /api/* to loopback:8000.
ENV INTERNAL_API_URL="http://127.0.0.1:8000"
ENV NEXT_PUBLIC_API_URL="http://127.0.0.1:8000"

WORKDIR /app/frontend

RUN corepack enable && corepack prepare pnpm@10.33.0 --activate

COPY frontend/package.json frontend/pnpm-lock.yaml frontend/pnpm-workspace.yaml ./
RUN pnpm install --frozen-lockfile

COPY frontend/ ./
RUN pnpm exec next build --webpack

# ---------------------------------------------------------------------------
# Stage 3 — runtime: Python 3.14 (backend) + the Node binary (frontend server)
# ---------------------------------------------------------------------------
FROM python:3.14-slim-bookworm AS runtime

ENV PYTHONUNBUFFERED=1 \
    NEXT_TELEMETRY_DISABLED=1 \
    PATH="/app/backend/.venv/bin:$PATH" \
    DJANGO_SETTINGS_MODULE="config.settings.production" \
    INTERNAL_API_URL="http://127.0.0.1:8000" \
    PORT=8080

RUN apt-get update && apt-get install --no-install-recommends -y \
      libpq5 \
      libstdc++6 \
      gettext \
    && rm -rf /var/lib/apt/lists/* \
    && addgroup --system app && adduser --system --ingroup app --home /home/app app

# Node.js runtime for `next start` (copied from the frontend build stage).
COPY --from=frontend-build /usr/local/bin/node /usr/local/bin/node

WORKDIR /app

COPY --from=backend-build --chown=app:app /app/backend /app/backend
COPY --from=frontend-build --chown=app:app /app/frontend /app/frontend

# collectstatic output + seeded media must be writable at boot.
RUN mkdir -p /app/backend/staticfiles /app/backend/src/media \
    && chown -R app:app /app/backend/staticfiles /app/backend/src/media

COPY deploy-free/start.sh /app/start.sh
RUN sed -i 's/\r$//g' /app/start.sh && chmod +x /app/start.sh

USER app

EXPOSE 8080

CMD ["/app/start.sh"]
