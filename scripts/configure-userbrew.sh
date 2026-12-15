#!/usr/bin/env bash
# MercadoMío userbrew bootstrap: applies blueprints for local/qa/prod (idempotent).
# Usage: ./scripts/configure-userbrew.sh [local|qa|prod] [--env-file <path>]
#        Defaults to local, auto-detects env file.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$SCRIPT_DIR/.."

ENV="${1:-local}"
shift || true

ENV_FILE=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --env-file) ENV_FILE="$2"; shift 2 ;;
    --env-file=*) ENV_FILE="${1#--env-file=}"; shift ;;
    *) echo "Uso: $0 [local|qa|prod] [--env-file <path>]" >&2; exit 1 ;;
  esac
done

case "$ENV" in
  local) DEPLOY_DIR="$REPO_ROOT/deploy/local" ;;
  qa)    DEPLOY_DIR="$REPO_ROOT/deploy/qa" ;;
  prod)  DEPLOY_DIR="$REPO_ROOT/deploy/prod" ;;
  *) echo "Entorno inválido: $ENV (local|qa|prod)" >&2; exit 1 ;;
esac

# Auto-detect env file
if [[ -z "$ENV_FILE" ]]; then
  for candidate in \
    "$DEPLOY_DIR/.env.$ENV" \
    "$DEPLOY_DIR/.env.local" \
    "$REPO_ROOT/docker/.env" \
    "$REPO_ROOT/docker/.env.local"; do
    if [[ -f "$candidate" ]]; then
      ENV_FILE="$candidate"
      break
    fi
  done
fi

[[ -f "$ENV_FILE" ]] || { echo "ERROR: no se encontró env file ($ENV_FILE)" >&2; exit 1; }
echo "==> Cargando entorno: $ENV_FILE"
set -a; source "$ENV_FILE"; set +a

# Vars requeridas
: "${USERBREW_URL:?USERBREW_URL requerido en $ENV_FILE}"
: "${ADMIN_TOKEN:?ADMIN_TOKEN requerido (o USERBREW_ADMIN_TOKEN)}"

echo "==> Userbrew: $USERBREW_URL"

# Health check
if ! curl -fsS --max-time 5 "$USERBREW_URL/health" -H "Authorization: Bearer $ADMIN_TOKEN" >/dev/null 2>&1; then
  if ! curl -fsS --max-time 5 "$USERBREW_URL/health" >/dev/null 2>&1; then
    echo "ERROR: userbrew no responde en $USERBREW_URL" >&2
    exit 1
  fi
fi

apply_blueprint() {
  local yaml_file="$1"
  local name="$2"
  echo "==> Aplicando blueprint: $name"
  local payload
  payload="$(python3 - "$yaml_file" <<'PY'
import sys, os, re, json
raw = open(sys.argv[1], encoding="utf-8").read()
def sub(m):
    var, default = m.group(1), m.group(2)
    val = os.environ.get(var, "")
    if val == "" and default is not None:
        return default
    if val == "":
        raise SystemExit(f"ERROR: variable ${{{var}}} sin definir en el env")
    return val
out = re.sub(r"\$\{([A-Za-z_][A-Za-z0-9_]*)(?::-([^}]*))?\}", sub, raw)
print(json.dumps({"yaml": out}))
PY
)"
  local report
  report="$(curl -fsS -X POST "$USERBREW_URL/admin/blueprints/apply" \
    -H "Authorization: Bearer $ADMIN_TOKEN" \
    -H 'Content-Type: application/json' \
    -d "$payload")"

  local app_id sentinel_id sentinel_token created warnings
  app_id="$(echo "$report" | python3 -c 'import sys,json;print(json.load(sys.stdin).get("application_id") or "")')"
  sentinel_id="$(echo "$report" | python3 -c 'import sys,json;print(json.load(sys.stdin).get("sentinel_id") or "")')"
  sentinel_token="$(echo "$report" | python3 -c 'import sys,json;print(json.load(sys.stdin).get("sentinel_token") or "")')"
  created="$(echo "$report" | python3 -c 'import sys,json;print(" ".join(json.load(sys.stdin).get("created_users") or []))')"
  warnings="$(echo "$report" | python3 -c 'import sys,json;print("; ".join(json.load(sys.stdin).get("warnings") or []))')"

  [[ -n "$app_id" ]] || { echo "ERROR: $name no devolvió application_id" >&2; echo "$report" | python3 -m json.tool >&2; return 1; }
  echo "   application_id: $app_id"
  [[ -n "$sentinel_id" ]] && echo "   sentinel_id: $sentinel_id"
  [[ -n "$created" ]] && echo "   created_users: $created"
  [[ -z "$warnings" ]] || echo "   warnings: $warnings"

  if [[ -n "$sentinel_token" && -n "${SENTINEL_TOKEN_FILE:-}" ]]; then
    if grep -q '^SENTINEL_TOKEN=' "$SENTINEL_TOKEN_FILE" 2>/dev/null; then
      sed -i.bak "s/^SENTINEL_TOKEN=.*/SENTINEL_TOKEN=$sentinel_token/" "$SENTINEL_TOKEN_FILE" && rm -f "$SENTINEL_TOKEN_FILE.bak"
    else
      printf '\nSENTINEL_TOKEN=%s\n' "$sentinel_token" >> "$SENTINEL_TOKEN_FILE"
    fi
    echo "   sentinel_token persistido en $SENTINEL_TOKEN_FILE"
  fi
}

# 1. self-host.yaml (app + oauth_clients + admin user)
apply_blueprint "$DEPLOY_DIR/self-host.yaml" "mercadomio (self-host)"

# 2. mercadomio-shop.yaml (customer app + Google + password)
apply_blueprint "$DEPLOY_DIR/mercadomio-shop.yaml" "mercadomio-shop"

# 3. mercadomio-m2m.yaml (B2M image storage)
apply_blueprint "$DEPLOY_DIR/mercadomio-m2m.yaml" "mercadomio-m2m"

echo "==> Bootstrap userbrew completado para $ENV"
