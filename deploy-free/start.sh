#!/bin/bash
# OpenMatchroom — single-container start script.
#
# One container, two processes:
#   1. Django backend (gunicorn) on loopback 127.0.0.1:8000  — internal only
#   2. Next.js frontend (`next start`) on 0.0.0.0:$PORT      — the public port
#
# The frontend's next.config.ts rewrites /api/* and /media/* to
# INTERNAL_API_URL server-side, so the browser only ever talks to $PORT.
#
# Boot order mirrors the project's own compose start scripts:
# migrate -> createadmin (idempotent) -> collectstatic -> [seed] -> serve.

set -o errexit
set -o pipefail
set -o nounset

export DJANGO_SETTINGS_MODULE="${DJANGO_SETTINGS_MODULE:-config.settings.production}"
export INTERNAL_API_URL="${INTERNAL_API_URL:-http://127.0.0.1:8000}"
PORT="${PORT:-8080}"

cd /app/backend

python manage.py migrate --noinput

# Guarded like backend/compose/local/django/start: only if the command exists.
if python manage.py help createadmin >/dev/null 2>&1; then
    python manage.py createadmin
fi

python manage.py collectstatic --noinput

# Demo data is opt-in: set SEED_DEMO=1 (idempotent seed: 4 LaLiga clubs,
# 68 players, 4 matches — the project's own seed_demo command).
if [ "${SEED_DEMO:-0}" = "1" ]; then
    python manage.py seed_demo
fi

# Backend on loopback only; the frontend is the single public surface.
gunicorn config.wsgi --bind 127.0.0.1:8000 --chdir=/app/backend \
    --workers "${GUNICORN_WORKERS:-2}" &
BACKEND_PID=$!
trap 'kill ${BACKEND_PID} 2>/dev/null || true' TERM INT EXIT

# Frontend in the foreground on the public port.
cd /app/frontend
exec node node_modules/next/dist/bin/next start --port "${PORT}" --hostname 0.0.0.0
