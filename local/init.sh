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
  (umask 077 && cp "${EXAMPLE_FILE}" "${ENV_FILE}")
  chmod 600 "${ENV_FILE}"
  echo "[init] Created ${ENV_FILE} from .env.example"
fi

# Populate missing random secrets in local/.env in-place (with 0600 permissions from creation).
set_if_empty() {
  local key="$1"
  local val="$2"
  if grep -qE "^${key}=$" "${ENV_FILE}"; then
    local tmp
    tmp="$(umask 077 && mktemp)"
    (
      umask 077
      awk -v k="${key}" -v v="${val}" '
        $0 == k "=" { print k "=" v; next }
        { print }
      ' "${ENV_FILE}" > "${tmp}"
    )
    chmod 600 "${tmp}"
    mv "${tmp}" "${ENV_FILE}"
    echo "[init] Generated ${key} in local/.env"
  fi
}

set_if_empty "N8N_ENCRYPTION_KEY" "$(gen_hex)"
set_if_empty "HERMES_API_KEY" "$(gen_hex)"
set_if_empty "HERMES_DASHBOARD_BASIC_AUTH_SECRET" "$(gen_token)"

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
HERMES_IMAGE_TAG="$(read_env_val HERMES_IMAGE_TAG "latest")"
HERMES_DASHBOARD_USERNAME="$(read_env_val HERMES_DASHBOARD_USERNAME "admin@ailab.local")"
HERMES_DASHBOARD_PASSWORD="$(read_env_val HERMES_DASHBOARD_PASSWORD "")"
HERMES_DASHBOARD_BASIC_AUTH_SECRET="$(read_env_val HERMES_DASHBOARD_BASIC_AUTH_SECRET "")"
HERMES_DASHBOARD_PUBLIC_URL="$(read_env_val HERMES_DASHBOARD_PUBLIC_URL "http://localhost:9119")"
TELEGRAM_BOT_TOKEN="$(read_env_val TELEGRAM_BOT_TOKEN "")"
TELEGRAM_ALLOWED_USERS="$(read_env_val TELEGRAM_ALLOWED_USERS "")"

EXISTING_HASH=""
if [[ -f "${HERMES_DIR}/.env" ]]; then
  EXISTING_HASH="$(awk -v k="HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH" 'index($0, k "=") == 1 { print substr($0, length(k) + 2); exit }' "${HERMES_DIR}/.env")"
fi

PASSWORD_TO_HASH="${HERMES_DASHBOARD_PASSWORD}"
if [[ -z "${PASSWORD_TO_HASH}" && -z "${EXISTING_HASH}" ]]; then
  PASSWORD_TO_HASH="${HERMES_API_KEY}"
fi

HERMES_DASHBOARD_PASSWORD_HASH="${EXISTING_HASH}"
if [[ -n "${PASSWORD_TO_HASH}" ]]; then
  if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    HERMES_DASHBOARD_PASSWORD_HASH="$(PW="${PASSWORD_TO_HASH}" docker run --rm --entrypoint "" \
      -e PW \
      "nousresearch/hermes-agent:${HERMES_IMAGE_TAG}" \
      sh -c 'for py in python3 python /opt/hermes/.venv/bin/python; do
        if command -v "$py" >/dev/null 2>&1 || [ -x "$py" ]; then
          "$py" -c "import os; from plugins.dashboard_auth.basic import hash_password; print(hash_password(os.environ[\"PW\"]))" && exit 0
        fi
      done
      exit 1' 2>/dev/null | tail -n 1 || true)"
  fi
  if [[ -z "${HERMES_DASHBOARD_PASSWORD_HASH}" ]]; then
    HERMES_DASHBOARD_PASSWORD_HASH="$(PW="${PASSWORD_TO_HASH}" python3 - <<'PYHASH' 2>/dev/null || true
import base64, hashlib, os, secrets
salt = secrets.token_bytes(16)
dk = hashlib.scrypt(os.environ["PW"].encode("utf-8"), salt=salt, n=16384, r=8, p=1, dklen=32)
print(f"scrypt$16384$8$1${base64.b64encode(salt).decode()}${base64.b64encode(dk).decode()}")
PYHASH
)"
  fi
fi

# Write local/data/hermes/.env with 0600 permissions from creation
# (without HERMES_DASHBOARD_SESSION_TOKEN so browser login works).
(
  umask 077
  cat > "${HERMES_DIR}/.env.tmp" <<EOF
OPENROUTER_API_KEY=${OPENROUTER_API_KEY}
API_SERVER_ENABLED=true
API_SERVER_HOST=0.0.0.0
API_SERVER_PORT=8642
API_SERVER_KEY=${HERMES_API_KEY}
HERMES_DASHBOARD=true
HERMES_DASHBOARD_PUBLIC_URL=${HERMES_DASHBOARD_PUBLIC_URL}
HERMES_DASHBOARD_BASIC_AUTH_USERNAME=${HERMES_DASHBOARD_USERNAME}
HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH=${HERMES_DASHBOARD_PASSWORD_HASH}
HERMES_DASHBOARD_BASIC_AUTH_SECRET=${HERMES_DASHBOARD_BASIC_AUTH_SECRET}
EOF
  if [[ -n "${TELEGRAM_BOT_TOKEN}" ]]; then
    echo "TELEGRAM_BOT_TOKEN=${TELEGRAM_BOT_TOKEN}" >> "${HERMES_DIR}/.env.tmp"
  fi
  if [[ -n "${TELEGRAM_ALLOWED_USERS}" ]]; then
    echo "TELEGRAM_ALLOWED_USERS=${TELEGRAM_ALLOWED_USERS}" >> "${HERMES_DIR}/.env.tmp"
  fi
)
chmod 600 "${HERMES_DIR}/.env.tmp"
mv "${HERMES_DIR}/.env.tmp" "${HERMES_DIR}/.env"

# Create or update local/data/hermes/config.yaml while preserving custom user sections.
HERMES_CFG="${HERMES_DIR}/config.yaml"
if [[ ! -f "${HERMES_CFG}" ]]; then
  cat > "${HERMES_CFG}" <<EOF
model:
  provider: openrouter
  default: ${OPENROUTER_MODEL}
webapp:
  enabled: true
  host: 0.0.0.0
  port: 9120
  public_url: ${HERMES_DASHBOARD_PUBLIC_URL}
EOF
  chmod 600 "${HERMES_CFG}"
  echo "[init] Created ${HERMES_CFG} (model: ${OPENROUTER_MODEL}, webapp enabled on :9120)"
else
  # Update model.default and ensure webapp block exists without clobbering custom sections.
  tmp_cfg="$(mktemp)"
  awk -v model="${OPENROUTER_MODEL}" -v pub="${HERMES_DASHBOARD_PUBLIC_URL}" '
    /^model:[[:space:]]*$/ { in_model=1; in_web=0; print; next }
    /^webapp:[[:space:]]*$/ { has_web=1; in_web=1; in_model=0; print; next }
    /^[^[:space:]]/ { in_model=0; in_web=0 }
    in_model && /^[[:space:]]+default:/ { print "  default: " model; next }
    in_web && /^[[:space:]]+public_url:/ { print "  public_url: " pub; next }
    { print }
    END {
      if (!has_web) {
        print "webapp:"
        print "  enabled: true"
        print "  host: 0.0.0.0"
        print "  port: 9120"
        print "  public_url: " pub
      }
    }
  ' "${HERMES_CFG}" > "${tmp_cfg}"
  mv "${tmp_cfg}" "${HERMES_CFG}"
  chmod 600 "${HERMES_CFG}"
  echo "[init] Updated ${HERMES_CFG} (model: ${OPENROUTER_MODEL}, webapp: :9120)"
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
