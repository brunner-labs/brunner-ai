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
  echo "[sync-config] Configuration synced."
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
    echo "Usage: $0 {status [--redact]|backup|sync-config|upgrade|repair-serve|show-urls}" >&2
    exit 1
    ;;
esac
