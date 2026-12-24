#!/usr/bin/env bash
set -euo pipefail

# Safely renders /mnt/data/config/.env, /mnt/data/hermes/.env, and updates
# /mnt/data/hermes/config.yaml without clobbering existing user customizations
# or previously persisted secrets on the 75 GB data volume.

DATA_ROOT="/mnt/data"
CONFIG_ENV="${DATA_ROOT}/config/.env"
HERMES_DIR="${DATA_ROOT}/hermes"
HERMES_ENV="${HERMES_DIR}/.env"
HERMES_CONFIG="${HERMES_DIR}/config.yaml"

mkdir -p "${DATA_ROOT}/config" "${HERMES_DIR}"

# Read an existing KEY=VALUE cleanly without shell-expanding '$' in scrypt hashes.
read_existing() {
  local file="$1"
  local key="$2"
  if [[ -f "${file}" ]]; then
    awk -v k="${key}" 'index($0, k "=") == 1 { print substr($0, length(k) + 2); exit }' "${file}"
  fi
}

TS_FQDN="${NEW_TS_FQDN:-$(read_existing "${CONFIG_ENV}" TS_FQDN)}"
TS_FQDN="${TS_FQDN:-localhost}"
TZ="${NEW_TZ:-$(read_existing "${CONFIG_ENV}" TZ)}"
TZ="${TZ:-UTC}"
OPENROUTER_API_KEY="${NEW_OPENROUTER_API_KEY:-$(read_existing "${CONFIG_ENV}" OPENROUTER_API_KEY)}"
OPENROUTER_MODEL="${NEW_OPENROUTER_MODEL:-$(read_existing "${CONFIG_ENV}" OPENROUTER_MODEL)}"
OPENROUTER_MODEL="${OPENROUTER_MODEL:-openrouter/free}"
N8N_ENCRYPTION_KEY="${NEW_N8N_ENCRYPTION_KEY:-$(read_existing "${CONFIG_ENV}" N8N_ENCRYPTION_KEY)}"
HERMES_API_KEY="${NEW_HERMES_API_KEY:-$(read_existing "${CONFIG_ENV}" HERMES_API_KEY)}"
TELEGRAM_BOT_TOKEN="${NEW_TELEGRAM_BOT_TOKEN:-$(read_existing "${CONFIG_ENV}" TELEGRAM_BOT_TOKEN)}"
TELEGRAM_ALLOWED_USERS="${NEW_TELEGRAM_ALLOWED_USERS:-$(read_existing "${CONFIG_ENV}" TELEGRAM_ALLOWED_USERS)}"
HERMES_IMAGE_TAG="${NEW_HERMES_IMAGE_TAG:-$(read_existing "${CONFIG_ENV}" HERMES_IMAGE_TAG)}"
HERMES_IMAGE_TAG="${HERMES_IMAGE_TAG:-latest}"
N8N_IMAGE_TAG="${NEW_N8N_IMAGE_TAG:-$(read_existing "${CONFIG_ENV}" N8N_IMAGE_TAG)}"
N8N_IMAGE_TAG="${N8N_IMAGE_TAG:-latest}"

HERMES_DASHBOARD_BASIC_AUTH_USERNAME="${NEW_HERMES_DASHBOARD_USERNAME:-$(read_existing "${CONFIG_ENV}" HERMES_DASHBOARD_BASIC_AUTH_USERNAME)}"
HERMES_DASHBOARD_BASIC_AUTH_USERNAME="${HERMES_DASHBOARD_BASIC_AUTH_USERNAME:-admin@ailab.local}"
HERMES_DASHBOARD_BASIC_AUTH_SECRET="$(read_existing "${CONFIG_ENV}" HERMES_DASHBOARD_BASIC_AUTH_SECRET)"
HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH="$(read_existing "${CONFIG_ENV}" HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH)"

# Auto-generate persistent keys if not supplied and not already on disk.
if [[ -z "${HERMES_API_KEY}" ]]; then
  HERMES_API_KEY="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
fi
if [[ -z "${N8N_ENCRYPTION_KEY}" ]]; then
  N8N_ENCRYPTION_KEY="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
fi
if [[ -z "${HERMES_DASHBOARD_BASIC_AUTH_SECRET}" ]]; then
  HERMES_DASHBOARD_BASIC_AUTH_SECRET="$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')"
fi

# Compute Hermes Basic Auth scrypt password hash when a new password is provided
# (or fall back to HERMES_API_KEY on first boot if no dashboard password was set yet
# so the browser login form is always enabled instead of failing closed).
PASSWORD_TO_HASH="${NEW_HERMES_DASHBOARD_PASSWORD:-}"
if [[ -z "${PASSWORD_TO_HASH}" && -z "${HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH}" ]]; then
  PASSWORD_TO_HASH="${HERMES_API_KEY}"
fi

if [[ -n "${PASSWORD_TO_HASH}" ]]; then
  echo "[render-config] Hashing Hermes Web UI Basic Auth password..."
  NEW_HASH=""
  if command -v docker >/dev/null 2>&1; then
    NEW_HASH="$(PW="${PASSWORD_TO_HASH}" docker run --rm --entrypoint "" \
      -e PW \
      "nousresearch/hermes-agent:${HERMES_IMAGE_TAG}" \
      sh -c 'for py in python3 python /opt/hermes/.venv/bin/python; do
        if command -v "$py" >/dev/null 2>&1 || [ -x "$py" ]; then
          "$py" -c "import os; from plugins.dashboard_auth.basic import hash_password; print(hash_password(os.environ[\"PW\"]))" && exit 0
        fi
      done
      exit 1' 2>/dev/null | tail -n 1 || true)"
  fi

  if [[ -n "${NEW_HASH}" ]]; then
    HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH="${NEW_HASH}"
  else
    # Fallback matching Hermes's standard scrypt format if container helper is unavailable.
    HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH="$(PW="${PASSWORD_TO_HASH}" python3 - <<'PYHASH'
import base64, hashlib, os, secrets
salt = secrets.token_bytes(16)
dk = hashlib.scrypt(os.environ["PW"].encode("utf-8"), salt=salt, n=16384, r=8, p=1, dklen=32)
print(f"scrypt$16384$8$1${base64.b64encode(salt).decode()}${base64.b64encode(dk).decode()}")
PYHASH
)"
  fi
fi

export TS_FQDN TZ OPENROUTER_API_KEY OPENROUTER_MODEL N8N_ENCRYPTION_KEY
export HERMES_API_KEY TELEGRAM_BOT_TOKEN TELEGRAM_ALLOWED_USERS
export HERMES_DASHBOARD_BASIC_AUTH_USERNAME HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH HERMES_DASHBOARD_BASIC_AUTH_SECRET
export HERMES_IMAGE_TAG N8N_IMAGE_TAG
export CONFIG_ENV HERMES_ENV HERMES_CONFIG

python3 - <<'PY'
import os
from pathlib import Path

def write_env_file(path: Path, pairs: list[tuple[str, str]], mode: int = 0o600) -> None:
    lines = []
    for k, v in pairs:
        clean = v.replace("\r", "").replace("\n", "")
        lines.append(f"{k}={clean}")
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text("\n".join(lines) + "\n", encoding="utf-8")
    os.chmod(tmp, mode)
    tmp.replace(path)

config_env = Path(os.environ["CONFIG_ENV"])
hermes_env = Path(os.environ["HERMES_ENV"])
hermes_cfg = Path(os.environ["HERMES_CONFIG"])

write_env_file(
    config_env,
    [
        ("TS_FQDN", os.environ["TS_FQDN"]),
        ("TZ", os.environ["TZ"]),
        ("OPENROUTER_API_KEY", os.environ["OPENROUTER_API_KEY"]),
        ("OPENROUTER_MODEL", os.environ["OPENROUTER_MODEL"]),
        ("N8N_ENCRYPTION_KEY", os.environ["N8N_ENCRYPTION_KEY"]),
        ("HERMES_API_KEY", os.environ["HERMES_API_KEY"]),
        ("HERMES_DASHBOARD_BASIC_AUTH_USERNAME", os.environ["HERMES_DASHBOARD_BASIC_AUTH_USERNAME"]),
        ("HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH", os.environ["HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH"]),
        ("HERMES_DASHBOARD_BASIC_AUTH_SECRET", os.environ["HERMES_DASHBOARD_BASIC_AUTH_SECRET"]),
        ("TELEGRAM_BOT_TOKEN", os.environ["TELEGRAM_BOT_TOKEN"]),
        ("TELEGRAM_ALLOWED_USERS", os.environ["TELEGRAM_ALLOWED_USERS"]),
        ("HERMES_IMAGE_TAG", os.environ["HERMES_IMAGE_TAG"]),
        ("N8N_IMAGE_TAG", os.environ["N8N_IMAGE_TAG"]),
    ],
)

# NOTE: Do NOT set HERMES_DASHBOARD_SESSION_TOKEN here — setting it switches Hermes
# Dashboard into desktop-only token mode and disables browser sign-in.
hermes_pairs = [
    ("OPENROUTER_API_KEY", os.environ["OPENROUTER_API_KEY"]),
    ("API_SERVER_ENABLED", "true"),
    ("API_SERVER_HOST", "0.0.0.0"),
    ("API_SERVER_PORT", "8642"),
    ("API_SERVER_KEY", os.environ["HERMES_API_KEY"]),
    ("HERMES_DASHBOARD", "true"),
    ("HERMES_DASHBOARD_PUBLIC_URL", f"https://{os.environ['TS_FQDN']}"),
    ("HERMES_DASHBOARD_BASIC_AUTH_USERNAME", os.environ["HERMES_DASHBOARD_BASIC_AUTH_USERNAME"]),
    ("HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH", os.environ["HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH"]),
    ("HERMES_DASHBOARD_BASIC_AUTH_SECRET", os.environ["HERMES_DASHBOARD_BASIC_AUTH_SECRET"]),
]
if os.environ.get("TELEGRAM_BOT_TOKEN"):
    hermes_pairs.append(("TELEGRAM_BOT_TOKEN", os.environ["TELEGRAM_BOT_TOKEN"]))
if os.environ.get("TELEGRAM_ALLOWED_USERS"):
    hermes_pairs.append(("TELEGRAM_ALLOWED_USERS", os.environ["TELEGRAM_ALLOWED_USERS"]))

write_env_file(hermes_env, hermes_pairs)

# Update model & gateway webapp settings in config.yaml while preserving any
# custom user sections (tools, memory, skills, gateways, etc.).
model_slug = os.environ["OPENROUTER_MODEL"]
public_url = f"https://{os.environ['TS_FQDN']}"
try:
    import yaml  # installed with cloud-init on Ubuntu 24.04

    data = {}
    if hermes_cfg.exists():
        loaded = yaml.safe_load(hermes_cfg.read_text(encoding="utf-8"))
        if isinstance(loaded, dict):
            data = loaded
    model_section = data.get("model")
    if not isinstance(model_section, dict):
        model_section = {}
    model_section["provider"] = "openrouter"
    model_section["default"] = model_slug
    data["model"] = model_section

    webapp_section = data.get("webapp")
    if not isinstance(webapp_section, dict):
        webapp_section = {}
    webapp_section["enabled"] = True
    webapp_section["host"] = "0.0.0.0"
    webapp_section["port"] = 9120
    webapp_section["public_url"] = public_url
    data["webapp"] = webapp_section

    tmp_cfg = hermes_cfg.with_suffix(".yaml.tmp")
    tmp_cfg.write_text(yaml.safe_dump(data, sort_keys=False), encoding="utf-8")
    os.chmod(tmp_cfg, 0o600)
    tmp_cfg.replace(hermes_cfg)
except ImportError:
    if not hermes_cfg.exists():
        hermes_cfg.write_text(
            f"model:\n  provider: openrouter\n  default: {model_slug}\n"
            f"webapp:\n  enabled: true\n  host: 0.0.0.0\n  port: 9120\n  public_url: {public_url}\n",
            encoding="utf-8",
        )
        os.chmod(hermes_cfg, 0o600)
PY

chown 1000:1000 "${HERMES_ENV}" "${HERMES_CONFIG}"
chmod 0600 "${CONFIG_ENV}" "${HERMES_ENV}" "${HERMES_CONFIG}"
echo "[render-config] Updated persistent configuration cleanly."
