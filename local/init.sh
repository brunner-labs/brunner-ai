#!/usr/bin/env bash
set -euo pipefail

# Initializes or syncs the local All-in-Docker AI Lab environment.
# - Creates local/data/{hermes,n8n,tailscale} (gitignored)
# - Copies local/.env.example -> local/.env if missing and generates random secrets
# - Writes local/data/hermes/.env and updates local/data/hermes/config.yaml
#   without clobbering existing custom Hermes settings.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${SCRIPT_DIR}/.env"
EXAMPLE_FILE="${SCRIPT_DIR}/.env.example"
DATA_DIR="${SCRIPT_DIR}/data"
HERMES_DIR="${DATA_DIR}/hermes"
N8N_DIR="${DATA_DIR}/n8n"
TS_DIR="${DATA_DIR}/tailscale"
WORKSPACE_DIR="${DATA_DIR}/workspace"

gen_hex() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 32
  else
    LC_ALL=C tr -dc 'a-f0-9' </dev/urandom | head -c 64
  fi
}

gen_token() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -base64 32 | tr '+/' '-_' | tr -d '='
  else
    LC_ALL=C tr -dc 'A-Za-z0-9_-' </dev/urandom | head -c 43
  fi
}

mkdir -p "${HERMES_DIR}" "${N8N_DIR}" "${TS_DIR}" "${WORKSPACE_DIR}/inbox" "${WORKSPACE_DIR}/notes"

if [[ ! -f "${ENV_FILE}" ]]; then
  cp "${EXAMPLE_FILE}" "${ENV_FILE}"
  chmod 600 "${ENV_FILE}"
  echo "[init] Created ${ENV_FILE} from .env.example"
fi

# Populate missing random secrets in local/.env in-place.
set_if_empty() {
  local key="$1"
  local val="$2"
  if grep -qE "^${key}=$" "${ENV_FILE}"; then
    local tmp
    tmp="$(mktemp)"
    awk -v k="${key}" -v v="${val}" '
      $0 == k "=" { print k "=" v; next }
      { print }
    ' "${ENV_FILE}" > "${tmp}"
    mv "${tmp}" "${ENV_FILE}"
    chmod 600 "${ENV_FILE}"
    echo "[init] Generated ${key} in local/.env"
  fi
}

set_if_empty "N8N_ENCRYPTION_KEY" "$(gen_hex)"
set_if_empty "HERMES_API_KEY" "$(gen_hex)"
set_if_empty "HERMES_DASHBOARD_SESSION_TOKEN" "$(gen_token)"

# Load values from local/.env safely (without executing arbitrary shell syntax).
read_env_val() {
  local key="$1"
  local default="${2:-}"
  local line
  line="$(grep -E "^${key}=" "${ENV_FILE}" | tail -n 1 || true)"
  if [[ -n "${line}" ]]; then
    printf '%s' "${line#*=}"
  else
    printf '%s' "${default}"
  fi
}

OPENROUTER_API_KEY="$(read_env_val OPENROUTER_API_KEY "")"
OPENROUTER_MODEL="$(read_env_val OPENROUTER_MODEL "openrouter/free")"
HERMES_API_KEY="$(read_env_val HERMES_API_KEY "")"
HERMES_DASHBOARD_SESSION_TOKEN="$(read_env_val HERMES_DASHBOARD_SESSION_TOKEN "")"
HERMES_DASHBOARD_PUBLIC_URL="$(read_env_val HERMES_DASHBOARD_PUBLIC_URL "http://localhost:9119")"
TELEGRAM_BOT_TOKEN="$(read_env_val TELEGRAM_BOT_TOKEN "")"
TELEGRAM_ALLOWED_USERS="$(read_env_val TELEGRAM_ALLOWED_USERS "")"

# Write local/data/hermes/.env
cat > "${HERMES_DIR}/.env" <<EOF
OPENROUTER_API_KEY=${OPENROUTER_API_KEY}
API_SERVER_ENABLED=true
API_SERVER_HOST=0.0.0.0
API_SERVER_PORT=8642
API_SERVER_KEY=${HERMES_API_KEY}
HERMES_DASHBOARD=true
HERMES_DASHBOARD_SESSION_TOKEN=${HERMES_DASHBOARD_SESSION_TOKEN}
HERMES_DASHBOARD_PUBLIC_URL=${HERMES_DASHBOARD_PUBLIC_URL}
EOF
if [[ -n "${TELEGRAM_BOT_TOKEN}" ]]; then
  echo "TELEGRAM_BOT_TOKEN=${TELEGRAM_BOT_TOKEN}" >> "${HERMES_DIR}/.env"
fi
if [[ -n "${TELEGRAM_ALLOWED_USERS}" ]]; then
  echo "TELEGRAM_ALLOWED_USERS=${TELEGRAM_ALLOWED_USERS}" >> "${HERMES_DIR}/.env"
fi
chmod 600 "${HERMES_DIR}/.env"

# Create or update local/data/hermes/config.yaml while preserving custom user sections.
HERMES_CFG="${HERMES_DIR}/config.yaml"
if [[ ! -f "${HERMES_CFG}" ]]; then
  cat > "${HERMES_CFG}" <<EOF
model:
  provider: openrouter
  default: ${OPENROUTER_MODEL}
EOF
  chmod 600 "${HERMES_CFG}"
  echo "[init] Created ${HERMES_CFG} (model: ${OPENROUTER_MODEL})"
else
  # Update only the `default:` line under `model:` if present; leave everything else intact.
  tmp_cfg="$(mktemp)"
  awk -v model="${OPENROUTER_MODEL}" '
    /^model:[[:space:]]*$/ { in_model=1; print; next }
    in_model && /^[^[:space:]]/ { in_model=0 }
    in_model && /^[[:space:]]+default:/ { print "  default: " model; next }
    { print }
  ' "${HERMES_CFG}" > "${tmp_cfg}"
  mv "${tmp_cfg}" "${HERMES_CFG}"
  chmod 600 "${HERMES_CFG}"
  echo "[init] Updated model.default -> ${OPENROUTER_MODEL} in ${HERMES_CFG}"
fi

# Seed starter Hermes skills non-destructively (preserves user edits).
STARTER_SKILLS="${SCRIPT_DIR}/../app/hermes-skills"
if [[ -d "${STARTER_SKILLS}" ]]; then
  mkdir -p "${HERMES_DIR}/skills"
  cp -rn "${STARTER_SKILLS}/." "${HERMES_DIR}/skills/" 2>/dev/null || true
fi

echo ""
echo "[init] Local AI Lab is ready!"
if [[ -z "${OPENROUTER_API_KEY}" ]]; then
  echo "  -> Next: add your OPENROUTER_API_KEY in local/.env, then re-run ./init.sh"
fi
echo "  -> Localhost mode : cd local && docker compose up -d"
echo "  -> Tailscale mode : cd local && docker compose --profile tailscale up -d"
