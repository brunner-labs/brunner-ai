#!/usr/bin/env bash
set -euo pipefail

# Day-2 maintenance CLI for the AI Lab VM.
# Invoked either manually over Tailscale SSH or remotely via GitHub Actions (lab-maintain.yml).
#
# Usage:
#   sudo ai-lab-maintain.sh status [--redact]
#   sudo ai-lab-maintain.sh backup
#   sudo ai-lab-maintain.sh upgrade
#   sudo ai-lab-maintain.sh sync-config
#   sudo ai-lab-maintain.sh seed-n8n [--force-workflows]
#   sudo ai-lab-maintain.sh repair-serve
#   sudo ai-lab-maintain.sh show-urls

MOUNT_POINT="/mnt/data"
COMPOSE_FILE="${MOUNT_POINT}/config/docker-compose.yml"
ENV_FILE="${MOUNT_POINT}/config/.env"
BACKUP_DIR="${MOUNT_POINT}/backups"

dc() {
  docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" "$@"
}

cmd_status() {
  local redact="${1:-}"
  echo "=== Persistent Volume (/mnt/data) ==="
  df -h "${MOUNT_POINT}"
  echo ""
  echo "=== Boot Volume (/) ==="
  df -h /
  echo ""
  echo "=== Containers ==="
  dc ps --format "table {{.Name}}\t{{.Image}}\t{{.Status}}"
  echo ""
  echo "=== Recent Backups ==="
  ls -lh "${BACKUP_DIR}" 2>/dev/null | tail -n 8 || echo "(none yet)"

  echo ""
  echo "=== Tailscale State ==="
  if [[ -s "${MOUNT_POINT}/tailscale/tailscaled.state" ]]; then
    echo "Tailscale node state (/mnt/data/tailscale): PERSISTED"
  else
    echo "Tailscale node state (/mnt/data/tailscale): NOT MIGRATED YET (run reboot action to migrate)"
  fi

  if [[ "${redact}" != "--redact" ]]; then
    echo ""
    echo "=== Tailscale Serve Routes ==="
    tailscale serve status || true
  else
    echo ""
    echo "=== Tailscale Serve Health ==="
    if tailscale serve status 2>/dev/null | grep -q "127.0.0.1:9120"; then
      echo "Hermes Webapp route (:443 -> 127.0.0.1:9120): OK"
    else
      echo "Hermes Webapp route: MISSING"
    fi
    if tailscale serve status 2>/dev/null | grep -q "127.0.0.1:5678"; then
      echo "n8n route (:8443 -> 127.0.0.1:5678): OK"
    else
      echo "n8n route: MISSING"
    fi
    if tailscale serve status 2>/dev/null | grep -q "127.0.0.1:8642"; then
      echo "Hermes API route (:8642 -> 127.0.0.1:8642): OK"
    else
      echo "Hermes API route: MISSING"
    fi
  fi
}

cmd_backup() {
  mkdir -p "${BACKUP_DIR}"
  local ts archive
  ts="$(date -u +%Y%m%dT%H%M%SZ)"
  archive="${BACKUP_DIR}/ai-lab-backup-${ts}.tar.gz"
  echo "[backup] Creating snapshot ${archive}..."
  tar -czf "${archive}" \
    -C "${MOUNT_POINT}" \
    --exclude="n8n/binaryData/tmp" \
    --exclude="hermes/logs/*.log.*" \
    hermes n8n workspace
  chmod 0600 "${archive}"
  echo "[backup] Snapshot created ($(du -h "${archive}" | awk '{print $1}'))."

  # Keep the 7 newest backups to protect the 75 GB disk budget.
  local count
  count="$(ls -1t "${BACKUP_DIR}"/ai-lab-backup-*.tar.gz 2>/dev/null | wc -l || echo 0)"
  if [[ "${count}" -gt 7 ]]; then
    ls -1t "${BACKUP_DIR}"/ai-lab-backup-*.tar.gz | tail -n +8 | xargs -r rm -f
    echo "[backup] Pruned old backups (retaining 7 most recent)."
  fi
}

cmd_sync_config() {
  local fqdn
  fqdn="$(tailscale status --json | jq -r '.Self.DNSName // ""' | sed 's/\.$//')"
  if [[ -n "${fqdn}" ]]; then
    export NEW_TS_FQDN="${fqdn}"
  fi
  /usr/local/bin/render-config.sh
  cmd_repair_serve
  echo "[sync-config] Recreating containers with updated configuration..."
  dc up -d --remove-orphans
  cmd_seed_n8n || echo "[sync-config] Warning: n8n auto-seeding did not complete (non-fatal)."
  echo "[sync-config] Configuration synced."
}

read_env_key() {
  local file="$1"
  local key="$2"
  if [[ -f "${file}" ]]; then
    awk -v k="${key}" 'index($0, k "=") == 1 { print substr($0, length(k) + 2); exit }' "${file}"
  fi
}

cmd_seed_n8n() {
  local force_workflows="${1:-}"
  local n8n_url="http://127.0.0.1:5678"
  local marker="${MOUNT_POINT}/n8n/.starter-workflows-seeded"

  echo "[seed-n8n] Waiting for n8n readiness (DB migrations & REST API)..."
  local ready=false
  for _ in $(seq 1 45); do
    if curl -fsS --max-time 3 -H "X-Forwarded-For: 127.0.0.1" "${n8n_url}/healthz/readiness" >/dev/null 2>&1; then
      ready=true
      break
    fi
    sleep 2
  done

  if [[ "${ready}" != "true" ]]; then
    echo "[seed-n8n] n8n did not respond on ${n8n_url}/healthz/readiness within 90s; skipping seeding for now."
    return 0
  fi

  local show_setup="unknown"
  local settings_body=""
  for _ in $(seq 1 15); do
    settings_body="$(curl -fsS --max-time 5 -H "X-Forwarded-For: 127.0.0.1" "${n8n_url}/rest/settings" 2>/dev/null || true)"
    if [[ -n "${settings_body}" ]]; then
      show_setup="$(printf '%s' "${settings_body}" | jq -r '
        (.data.userManagement // .userManagement // {}) as $um |
        if ($um.showSetupOnFirstLoad == true or $um.isInstanceOwnerSetUp == false) then "true"
        elif ($um.showSetupOnFirstLoad == false or $um.isInstanceOwnerSetUp == true) then "false"
        else "unknown" end
      ' 2>/dev/null || echo "unknown")"
      if [[ "${show_setup}" == "true" || "${show_setup}" == "false" ]]; then
        break
      fi
    fi
    sleep 2
  done
  echo "[seed-n8n] Owner setup needed: ${show_setup}"

  if [[ "${show_setup}" == "true" ]]; then
    local owner_email="${NEW_N8N_OWNER_EMAIL:-${N8N_OWNER_EMAIL:-admin@ailab.local}}"
    local owner_password="${NEW_N8N_OWNER_PASSWORD:-${N8N_OWNER_PASSWORD:-${NEW_HERMES_DASHBOARD_PASSWORD:-}}}"
    local owner_first="${NEW_N8N_OWNER_FIRST_NAME:-${N8N_OWNER_FIRST_NAME:-Lab}}"
    local owner_last="${NEW_N8N_OWNER_LAST_NAME:-${N8N_OWNER_LAST_NAME:-Owner}}"

    if [[ -n "${owner_email}" && -n "${owner_password}" ]]; then
      echo "[seed-n8n] Creating initial n8n owner account..."
      local payload http_code resp_file
      resp_file="$(mktemp)"
      payload="$(jq -n \
        --arg email "${owner_email}" \
        --arg password "${owner_password}" \
        --arg firstName "${owner_first}" \
        --arg lastName "${owner_last}" \
        '{email: $email, password: $password, firstName: $firstName, lastName: $lastName}')"
      http_code="$(curl -sS -o "${resp_file}" -w '%{http_code}' --max-time 15 \
        -X POST "${n8n_url}/rest/owner/setup" \
        -H "Content-Type: application/json" \
        -H "X-Forwarded-For: 127.0.0.1" \
        -d "${payload}" || echo "000")"
      if [[ "${http_code}" == "200" || "${http_code}" == "201" ]]; then
        echo "[seed-n8n] Created n8n owner account cleanly."
        sleep 2
        show_setup="$(curl -fsS --max-time 5 -H "X-Forwarded-For: 127.0.0.1" "${n8n_url}/rest/settings" 2>/dev/null \
          | jq -r '(.data.userManagement // .userManagement // {}) as $um | if ($um.showSetupOnFirstLoad == false or $um.isInstanceOwnerSetUp == true) then "false" else "true" end' 2>/dev/null || echo "false")"
      else
        echo "[seed-n8n] Warning: /rest/owner/setup returned HTTP ${http_code}: $(cat "${resp_file}")"
        echo "[seed-n8n] (n8n passwords require 8+ chars with at least 1 uppercase letter and 1 number.)"
      fi
      rm -f "${resp_file}"
    else
      echo "[seed-n8n] n8n owner setup not yet completed (set N8N_OWNER_EMAIL & N8N_OWNER_PASSWORD secrets or finish the browser setup screen, then run 'sync-config' to auto-seed credentials & starter workflows)."
      return 0
    fi
  fi

  if [[ "${show_setup}" != "false" ]]; then
    echo "[seed-n8n] Skipping credential/workflow import (owner setup status=${show_setup})."
    return 0
  fi

  local hermes_key openrouter_key
  hermes_key="$(read_env_key "${ENV_FILE}" HERMES_API_KEY)"
  openrouter_key="$(read_env_key "${ENV_FILE}" OPENROUTER_API_KEY)"

  if [[ -n "${hermes_key}" || -n "${openrouter_key}" ]]; then
    echo "[seed-n8n] Syncing Hermes & OpenRouter credentials into n8n..."
    HERMES_KEY_IN="${hermes_key}" OPENROUTER_KEY_IN="${openrouter_key}" python3 - <<'PY' \
      | docker exec -i -u node n8n sh -c '
          set -eu
          dir="$(mktemp -d /tmp/n8n-seed.XXXXXX)"
          trap '\''rm -rf "$dir"'\'' EXIT
          chmod 700 "$dir"
          cat > "$dir/creds.json"
          chmod 600 "$dir/creds.json"
          n8n import:credentials --input="$dir/creds.json"
        '
import json, os

creds = []
hermes_key = os.environ.get("HERMES_KEY_IN", "").strip()
or_key = os.environ.get("OPENROUTER_KEY_IN", "").strip()

if hermes_key:
    creds.append({
        "id": "ailabcredhermes1",
        "name": "Hermes Agent API",
        "type": "httpHeaderAuth",
        "data": {"name": "Authorization", "value": f"Bearer {hermes_key}"},
    })
if or_key:
    creds.append({
        "id": "ailabcredorhdr01",
        "name": "OpenRouter",
        "type": "httpHeaderAuth",
        "data": {"name": "Authorization", "value": f"Bearer {or_key}"},
    })
    creds.append({
        "id": "ailabcredorapi01",
        "name": "OpenRouter Account",
        "type": "openRouterApi",
        "data": {"apiKey": or_key},
    })

print(json.dumps(creds))
PY
    echo "[seed-n8n] Credentials synced cleanly."
  fi

  if [[ ! -f "${marker}" || "${force_workflows}" == "--force-workflows" ]]; then
    echo "[seed-n8n] Importing pre-wired starter workflows into n8n..."
    docker exec -u node n8n n8n import:workflow --separate --input=/templates
    echo "[seed-n8n] Publishing on-demand form workflows (model-arena, roundtable, photo-id, summarizer)..."
    for wf_id in ailabwf000000002 ailabwf000000005 ailabwf000000006 ailabwf000000007; do
      docker exec -u node n8n n8n publish:workflow --id="${wf_id}" >/dev/null 2>&1 \
        || docker exec -u node n8n n8n update:workflow --id="${wf_id}" --active=true >/dev/null 2>&1 \
        || echo "[seed-n8n] Warning: could not auto-publish ${wf_id} (can be published in n8n UI)."
    done
    echo "[seed-n8n] Restarting n8n to activate live /form/* routes..."
    docker restart n8n >/dev/null
    touch "${marker}"
    chown 1000:1000 "${marker}" || true
    echo "[seed-n8n] Starter workflows imported and form links published."
  else
    echo "[seed-n8n] Starter workflows already seeded (preserving user edits)."
  fi
}

cmd_upgrade() {
  cmd_backup
  echo "[upgrade] Pulling latest container images..."
  dc pull
  echo "[upgrade] Restarting containers..."
  dc up -d --remove-orphans
  echo "[upgrade] Pruning unused old images..."
  docker image prune -f >/dev/null
  echo "[upgrade] Upgrade complete."
  cmd_status --redact
}

cmd_repair_serve() {
  echo "[repair-serve] Re-applying private Tailscale Serve routes..."
  tailscale serve --bg --https=443 http://127.0.0.1:9120
  tailscale serve --bg --https=8443 http://127.0.0.1:5678
  tailscale serve --bg --https=8642 http://127.0.0.1:8642
  echo "[repair-serve] Done."
}

cmd_show_urls() {
  local fqdn
  fqdn="$(tailscale status --json | jq -r '.Self.DNSName // ""' | sed 's/\.$//')"
  echo "Hermes Web UI : https://${fqdn}"
  echo "n8n Workflows : https://${fqdn}:8443"
  echo "Hermes API    : https://${fqdn}:8642/v1"
}

case "${1:-}" in
  status)
    cmd_status "${2:-}"
    ;;
  backup)
    cmd_backup
    ;;
  sync-config)
    cmd_sync_config
    ;;
  seed-n8n)
    cmd_seed_n8n "${2:-}"
    ;;
  upgrade)
    cmd_upgrade
    ;;
  repair-serve)
    cmd_repair_serve
    ;;
  show-urls)
    cmd_show_urls
    ;;
  *)
    echo "Usage: $0 {status [--redact]|backup|sync-config|seed-n8n [--force-workflows]|upgrade|repair-serve|show-urls}" >&2
    exit 1
    ;;
esac
