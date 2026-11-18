#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$SCRIPT_DIR/.."
COMPOSE_DIR="$REPO_ROOT/docker"
COMPOSE_FILE="$COMPOSE_DIR/docker-compose.yml"

SENTINEL="/tmp/mercadomio-docker-ready"

compose() { docker compose -f "$COMPOSE_FILE" --env-file "$COMPOSE_DIR/.env" "$@"; }

echo "🐳 Starting Docker stack (app infra)..."
echo "   (stopping app containers first — backend/frontend run on the host)"
compose stop backend frontend 2>/dev/null || true
compose up -d --build redis mongo 2>&1

echo "⏳ Waiting for Redis..."
redis_ready=0
for _ in $(seq 1 60); do
  if compose exec -T redis redis-cli ping | grep -q PONG > /dev/null 2>&1; then
    redis_ready=1
    break
  fi
  sleep 0.5
done
if [ "$redis_ready" -ne 1 ]; then
  echo "❌ Redis not reachable after 30s" >&2
  exit 1
fi
echo "✅ Redis ready (container :6379, host :5212)"

# Local dev runs MongoDB via Docker on host :5211 (native mongod is not
# available on this host — see docs/setup.md §4). Verify it is up before
# declaring the stack ready.
echo "⏳ Waiting for MongoDB (docker :5211)..."
if ! docker compose -f "$COMPOSE_FILE" --env-file "$COMPOSE_DIR/.env" ps -q mongo 2>/dev/null | grep -q .; then
  echo "   ⚠️  mongo service not found in compose stack" >&2
fi
# Wait (bounded) for Mongo to accept TCP on the host-mapped port so startup
# fails fast instead of hanging forever if the mapping is misconfigured.
mongo_ready=0
for _ in $(seq 1 60); do
  if (echo > /dev/tcp/localhost/5211) >/dev/null 2>&1; then
    mongo_ready=1
    break
  fi
  sleep 0.5
done
if [ "$mongo_ready" -ne 1 ]; then
  echo "❌ MongoDB not reachable on localhost:5211 after 30s" >&2
  exit 1
fi
echo "✅ MongoDB ready (docker :5211)"

touch "$SENTINEL"
echo "✅ Docker stack fully ready — backend, frontend and admin can start"
