#!/usr/bin/env bash
set -euo pipefail

# Idempotent boot script invoked by ai-lab.service on every boot.
# 1. Waits for the 75 GB OCI paravirtualized block volume and mounts it at /mnt/data
#    (formatting ONLY if unformatted, so OS rebuilds never wipe persistent data).
# 2. Joins Tailscale (supports OAuth client secrets tskey-client-* and auth keys tskey-auth-*)
#    and scrubs the bootstrap auth key from disk once joined.
# 3. Discovers the Tailscale MagicDNS FQDN dynamically, renders persistent configs,
#    configures Tailscale Serve HTTPS routes, and launches Docker Compose.

DEVICE_LINK="/dev/oracleoci/oraclevdb"
MOUNT_POINT="/mnt/data"
BOOTSTRAP_ENV="/etc/ai-lab/bootstrap.env"

log() {
  echo "[ai-lab-bootstrap] $*"
}

# 1. Wait for OCI paravirtualized block volume attachment (can arrive after VM boot).
log "Waiting for persistent block device ${DEVICE_LINK}..."
for _ in $(seq 1 60); do
  if [[ -b "${DEVICE_LINK}" ]]; then
    break
  fi
  sleep 5
done

if [[ ! -b "${DEVICE_LINK}" ]]; then
  log "ERROR: Block device ${DEVICE_LINK} did not appear within 300s."
  exit 1
fi

REAL_DEV="$(readlink -f "${DEVICE_LINK}")"
log "Found persistent block device: ${REAL_DEV}"

# 2. Format ONLY if there is no existing filesystem on the persistent volume.
EXISTING_FS="$(blkid -o value -s TYPE "${REAL_DEV}" || true)"
if [[ -z "${EXISTING_FS}" ]]; then
  log "No existing filesystem detected on ${REAL_DEV}; formatting as ext4 (ai-lab-data)..."
  mkfs.ext4 -F -L ai-lab-data "${REAL_DEV}"
  udevadm settle || true
else
  log "Detected existing ${EXISTING_FS} filesystem on ${REAL_DEV}; preserving data."
fi

mkdir -p "${MOUNT_POINT}"
DEV_UUID="$(blkid -p -o value -s UUID "${REAL_DEV}" || blkid -o value -s UUID "${REAL_DEV}")"

if ! grep -q "${DEV_UUID}" /etc/fstab; then
  echo "UUID=${DEV_UUID} ${MOUNT_POINT} ext4 defaults,nofail,discard 0 2" >> /etc/fstab
  log "Added UUID=${DEV_UUID} mount entry to /etc/fstab."
fi

if ! mountpoint -q "${MOUNT_POINT}"; then
  mount "${MOUNT_POINT}"
  log "Mounted ${MOUNT_POINT}."
fi

# 3. Ensure persistent directory tree & UID 1000 ownership (matches ubuntu, n8n, hermes).
mkdir -p \
  "${MOUNT_POINT}/config" \
  "${MOUNT_POINT}/hermes" \
  "${MOUNT_POINT}/n8n" \
  "${MOUNT_POINT}/n8n-templates" \
  "${MOUNT_POINT}/tailscale" \
  "${MOUNT_POINT}/workspace/inbox" \
  "${MOUNT_POINT}/workspace/notes" \
  "${MOUNT_POINT}/backups"

chmod 0700 "${MOUNT_POINT}/tailscale"

chown -R 1000:1000 \
  "${MOUNT_POINT}/hermes" \
  "${MOUNT_POINT}/n8n" \
  "${MOUNT_POINT}/n8n-templates" \
  "${MOUNT_POINT}/workspace"

# Copy latest compose & starter workflows from image into persistent volume.
cp /opt/ai-lab/docker-compose.yml "${MOUNT_POINT}/config/docker-compose.yml"
if [[ -d /opt/ai-lab/templates ]]; then
  cp -f /opt/ai-lab/templates/*.json "${MOUNT_POINT}/n8n-templates/" 2>/dev/null || true
  chown -R 1000:1000 "${MOUNT_POINT}/n8n-templates"
fi

# Seed starter Hermes skills non-destructively (never overwrites user-edited skills).
if [[ -d /opt/ai-lab/hermes-skills ]]; then
  mkdir -p "${MOUNT_POINT}/hermes/skills"
  cp -rn /opt/ai-lab/hermes-skills/. "${MOUNT_POINT}/hermes/skills/" 2>/dev/null || true
  chown -R 1000:1000 "${MOUNT_POINT}/hermes/skills"
fi

# 4. Load bootstrap env if present (first boot or freshly replaced boot disk).
if [[ -f "${BOOTSTRAP_ENV}" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "${BOOTSTRAP_ENV}"
  set +a
fi

# 4b. Persist Tailscale node state on /mnt/data/tailscale so OS-only boot-disk
# rebuilds keep the exact same Tailscale machine ID, IP, hostname, and TLS certs.
TS_STATE_DIR="${MOUNT_POINT}/tailscale"
TS_DROPIN_DIR="/etc/systemd/system/tailscaled.service.d"
TS_DROPIN="${TS_DROPIN_DIR}/ai-lab-state.conf"
TAILSCALED_BIN="$(command -v tailscaled || echo /usr/sbin/tailscaled)"

DESIRED_DROPIN="[Unit]
After=mnt-data.mount
Wants=mnt-data.mount

[Service]
ExecStart=
ExecStart=${TAILSCALED_BIN} --state=${TS_STATE_DIR}/tailscaled.state --statedir=${TS_STATE_DIR} --socket=/run/tailscale/tailscaled.sock --port=\${PORT} \$FLAGS"

if [[ ! -f "${TS_DROPIN}" ]] || [[ "$(cat "${TS_DROPIN}")" != "${DESIRED_DROPIN}" ]]; then
  log "Configuring tailscaled to store persistent state in ${TS_STATE_DIR}..."
  systemctl stop tailscaled || true

  # If /mnt/data/tailscale has no saved state yet, migrate any existing state
  # from /var/lib/tailscale (handles migrating an existing live VM on reboot;
  # on OS rebuilds where /mnt/data/tailscale/tailscaled.state already exists,
  # preserve it untouched so the existing Tailscale machine identity is reused).
  if [[ ! -s "${TS_STATE_DIR}/tailscaled.state" && -s /var/lib/tailscale/tailscaled.state ]]; then
    log "Migrating existing Tailscale state from /var/lib/tailscale to ${TS_STATE_DIR}..."
    cp -a /var/lib/tailscale/. "${TS_STATE_DIR}/"
    chmod 0700 "${TS_STATE_DIR}"
  fi

  mkdir -p "${TS_DROPIN_DIR}"
  printf '%s\n' "${DESIRED_DROPIN}" > "${TS_DROPIN}"
  chmod 0644 "${TS_DROPIN}"
  systemctl daemon-reload
  systemctl start tailscaled
elif ! systemctl is-active --quiet tailscaled; then
  log "Restarting tailscaled now that ${MOUNT_POINT} is mounted..."
  systemctl restart tailscaled
fi

# 5. Join Tailscale if not already running/authenticated.
TS_AUTH_KEY="$(printf '%s' "${TS_AUTH_KEY:-}" | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
TS_HOSTNAME="$(printf '%s' "${TS_HOSTNAME:-ai-lab}" | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
TS_TAGS="$(printf '%s' "${TS_TAGS:-tag:ai-lab}" | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"

# Wait briefly for tailscaled to finish loading persisted state before deciding
# whether enrollment via `tailscale up` is needed.
TS_STATE="NoState"
for _ in $(seq 1 30); do
  TS_STATE="$(tailscale status --json 2>/dev/null | jq -r '.BackendState // "NoState"' || echo "NoState")"
  if [[ "${TS_STATE}" != "NoState" && "${TS_STATE}" != "Starting" ]]; then
    break
  fi
  sleep 1
done
log "Current Tailscale BackendState: ${TS_STATE}"
if [[ "${TS_STATE}" != "Running" ]]; then
  if [[ -z "${TS_AUTH_KEY}" ]]; then
    log "ERROR: Tailscale is not running and TS_AUTH_KEY is empty. Check GitHub Secret TS_OAUTH_SECRET."
    exit 1
  fi

  # Log safe key-type prefix only (never the secret itself) for Console History diagnostics.
  if [[ "${TS_AUTH_KEY}" == tskey-client-* ]]; then
    log "Detected Tailscale OAuth client secret (tskey-client-*); tags=${TS_TAGS}"
  elif [[ "${TS_AUTH_KEY}" == tskey-auth-* ]]; then
    log "Detected Tailscale auth key (tskey-auth-*); tags=${TS_TAGS}"
  else
    log "WARNING: TS_AUTH_KEY does not start with tskey-client- or tskey-auth- (did you paste the OAuth Client ID instead of Client Secret?)."
  fi

  TS_UP_ARGS=(
    "--ssh"
    "--timeout=60s"
    "--hostname=${TS_HOSTNAME:-ai-lab}"
  )

  if [[ "${TS_AUTH_KEY}" == tskey-client-* ]]; then
    # Tailscale OAuth client secret: non-expiring, requires tag advertisement.
    if [[ "${TS_AUTH_KEY}" == *"?"* ]]; then
      TS_UP_ARGS+=("--auth-key=${TS_AUTH_KEY}")
    else
      TS_UP_ARGS+=("--auth-key=${TS_AUTH_KEY}?ephemeral=false&preauthorized=true")
    fi
    TS_UP_ARGS+=("--advertise-tags=${TS_TAGS:-tag:ai-lab}")
  else
    TS_UP_ARGS+=("--auth-key=${TS_AUTH_KEY}")
    if [[ -n "${TS_TAGS:-}" ]]; then
      TS_UP_ARGS+=("--advertise-tags=${TS_TAGS}")
    fi
  fi

  log "Bringing up Tailscale with Tailscale SSH enabled..."
  tailscale up "${TS_UP_ARGS[@]}"
fi

# Scrub one-time bootstrap secrets file after Tailscale joins so OAuth secret
# does not remain on the boot disk long-term.
TS_FQDN=""
for _ in $(seq 1 30); do
  TS_FQDN="$(tailscale status --json 2>/dev/null | jq -r '.Self.DNSName // ""' | sed 's/\.$//' || true)"
  if [[ -n "${TS_FQDN}" ]]; then
    break
  fi
  sleep 2
done

if [[ -z "${TS_FQDN}" ]]; then
  log "ERROR: Could not determine Tailscale MagicDNS FQDN. Ensure MagicDNS & HTTPS are enabled in Tailscale Admin."
  exit 1
fi

# 6. Render persistent config on /mnt/data (preserving existing data if boot disk was rebuilt).
if [[ -f "${BOOTSTRAP_ENV}" ]]; then
  NEW_TS_FQDN="${TS_FQDN}" \
  NEW_TZ="${TZ:-UTC}" \
  NEW_OPENROUTER_API_KEY="${OPENROUTER_API_KEY:-}" \
  NEW_OPENROUTER_MODEL="${OPENROUTER_MODEL:-}" \
  NEW_N8N_ENCRYPTION_KEY="${N8N_ENCRYPTION_KEY:-}" \
  NEW_HERMES_API_KEY="${HERMES_API_KEY:-}" \
  NEW_HERMES_DASHBOARD_USERNAME="${HERMES_DASHBOARD_USERNAME:-admin@ailab.local}" \
  NEW_HERMES_DASHBOARD_PASSWORD="${HERMES_DASHBOARD_PASSWORD:-}" \
  NEW_TELEGRAM_BOT_TOKEN="${TELEGRAM_BOT_TOKEN:-}" \
  NEW_TELEGRAM_ALLOWED_USERS="${TELEGRAM_ALLOWED_USERS:-}" \
  NEW_HERMES_IMAGE_TAG="${HERMES_IMAGE_TAG:-latest}" \
  NEW_N8N_IMAGE_TAG="${N8N_IMAGE_TAG:-latest}" \
  /usr/local/bin/render-config.sh

  rm -f "${BOOTSTRAP_ENV}"
  log "Removed temporary bootstrap credentials file."
else
  # Reboot path: just ensure TS_FQDN stays synced without overwriting secrets.
  NEW_TS_FQDN="${TS_FQDN}" /usr/local/bin/render-config.sh
fi

# 7. Configure Tailscale Serve HTTPS routes (private to tailnet only; zero Funnel).
log "Configuring Tailscale Serve private HTTPS routes..."
tailscale serve --bg --https=443 http://127.0.0.1:9120
tailscale serve --bg --https=8443 http://127.0.0.1:5678
tailscale serve --bg --https=8642 http://127.0.0.1:8642

# 8. Start/update Docker Compose stack.
log "Starting AI Lab containers..."
docker compose \
  -f "${MOUNT_POINT}/config/docker-compose.yml" \
  --env-file "${MOUNT_POINT}/config/.env" \
  up -d --remove-orphans

# 9. Ensure weekly automatic backups (auto-pruned to 7 snapshots) are enabled.
/usr/local/bin/ai-lab-maintain.sh install-backup-timer || log "Warning: could not install backup timer (non-fatal)."

# 10. Optionally create the n8n owner account and seed Hermes/OpenRouter credentials + starter workflows.
log "Running n8n auto-seeding check..."
NEW_N8N_OWNER_EMAIL="${N8N_OWNER_EMAIL:-${HERMES_DASHBOARD_USERNAME:-admin@ailab.local}}" \
NEW_N8N_OWNER_PASSWORD="${N8N_OWNER_PASSWORD:-${HERMES_DASHBOARD_PASSWORD:-}}" \
NEW_N8N_OWNER_FIRST_NAME="${N8N_OWNER_FIRST_NAME:-Lab}" \
NEW_N8N_OWNER_LAST_NAME="${N8N_OWNER_LAST_NAME:-Owner}" \
/usr/local/bin/ai-lab-maintain.sh seed-n8n || log "Warning: n8n auto-seeding did not complete (non-fatal)."

log "AI Lab bootstrap complete."
