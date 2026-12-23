#!/usr/bin/env bash
set -euo pipefail

# OpenSUSE Lima VM QA Harness for usb-kit/
# Spins up a clean openSUSE Leap or Tumbleweed VM via `limactl`, mounts a generated
# USB payload read-only at /mnt/usb, and runs the real `bash /mnt/usb/unwrap.sh` flow.
#
# Usage:
#   # Offline smoke test (no Tailscale key needed; tests zypper, Docker, userspace Tailscale, Caddy, Launchpad):
#   ./usb-kit/qa-suse-vm.sh
#   ./usb-kit/qa-suse-vm.sh --distro tumbleweed
#
#   # Full live E2E test against your running cloud AI Lab (use an EPHEMERAL tag:operator key!):
#   # Optional: pass LAB_LOGIN_PASS (and LAB_LOGIN_USER, default admin@ailab.local) to test the Launchpad sign-in card.
#   TS_FQDN="ai-lab.tail12345.ts.net" TS_AUTHKEY="tskey-auth-ephemeral..." LAB_LOGIN_PASS="YourLabPassword1" \
#     ./usb-kit/qa-suse-vm.sh --live
#
#   # Keep the VM alive after QA to click around in your Mac browser:
#   ./usb-kit/qa-suse-vm.sh --live --keep
#
#   # Delete any kept QA VMs:
#   ./usb-kit/qa-suse-vm.sh --cleanup

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

DISTRO="leap"
MODE="offline"
KEEP_VM=false
CLEANUP_ONLY=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --distro)
      DISTRO="${2:-}"
      shift 2
      ;;
    --live)
      MODE="live"
      shift
      ;;
    --offline)
      MODE="offline"
      shift
      ;;
    --keep)
      KEEP_VM=true
      shift
      ;;
    --cleanup)
      CLEANUP_ONLY=true
      shift
      ;;
    -h|--help)
      sed -n '3,22p' "$0"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

if ! command -v limactl >/dev/null 2>&1; then
  echo "Error: limactl not found. Install with: brew install lima" >&2
  exit 1
fi

if [[ "${CLEANUP_ONLY}" == "true" ]]; then
  for name in ai-lab-qa-leap ai-lab-qa-tumbleweed; do
    if limactl list -q 2>/dev/null | grep -qx "${name}"; then
      echo "[qa] Deleting Lima VM ${name}..."
      limactl delete -f "${name}"
    fi
  done
  echo "[qa] Cleanup complete."
  exit 0
fi

case "${DISTRO}" in
  leap)
    LIMA_IMAGE_TEMPLATE="template://_images/opensuse-leap"
    VM_NAME="ai-lab-qa-leap"
    ;;
  tumbleweed)
    LIMA_IMAGE_TEMPLATE="template://_images/opensuse"
    VM_NAME="ai-lab-qa-tumbleweed"
    ;;
  *)
    echo "Error: --distro must be 'leap' or 'tumbleweed' (got '${DISTRO}')." >&2
    exit 1
    ;;
esac

if [[ "${MODE}" == "live" ]]; then
  if [[ -z "${TS_FQDN:-}" || -z "${TS_AUTHKEY:-}" ]]; then
    echo "Error: --live mode requires TS_FQDN and TS_AUTHKEY (use an ephemeral tag:operator key!)." >&2
    exit 1
  fi
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ai-lab-qa.XXXXXX")"
USB_DIR="${WORK_DIR}/usb"
LIMA_YAML="${WORK_DIR}/lima.yaml"

cleanup() {
  rm -rf "${WORK_DIR}"
  if [[ "${KEEP_VM}" != "true" ]]; then
    if limactl list -q 2>/dev/null | grep -qx "${VM_NAME}"; then
      echo "[qa] Tearing down temporary VM ${VM_NAME}..."
      limactl delete -f "${VM_NAME}" >/dev/null 2>&1 || true
    fi
  fi
}
trap cleanup EXIT

# Remove any leftover QA VM with the same name so we always test from a clean slate.
if limactl list -q 2>/dev/null | grep -qx "${VM_NAME}"; then
  echo "[qa] Removing existing VM ${VM_NAME} for a clean-room run..."
  limactl delete -f "${VM_NAME}"
fi

echo "[qa] Step 1: Generating simulated USB drive via prepare-usb.sh..."
if [[ "${MODE}" == "live" ]]; then
  TS_FQDN="${TS_FQDN}" \
  TS_AUTHKEY="${TS_AUTHKEY}" \
  TS_BRIDGE_HOSTNAME="ai-lab-qa-${DISTRO}" \
  GIFT_HEADING="Merry Christmas — QA Live Test" \
  GIFT_MESSAGE="Running live E2E verification from an openSUSE ${DISTRO} Lima VM." \
  LAB_LOGIN_USER="${LAB_LOGIN_USER:-admin@ailab.local}" \
  LAB_LOGIN_PASS="${LAB_LOGIN_PASS:-}" \
    "${SCRIPT_DIR}/prepare-usb.sh" "${USB_DIR}" >/dev/null
else
  TS_FQDN="ai-lab.example.ts.net" \
  TS_AUTHKEY="tskey-auth-qa-placeholder" \
  TS_BRIDGE_HOSTNAME="ai-lab-qa-${DISTRO}" \
  GIFT_HEADING="Merry Christmas — QA Smoke Test" \
  GIFT_MESSAGE="Running offline verification from an openSUSE ${DISTRO} Lima VM." \
  LAB_LOGIN_USER="${LAB_LOGIN_USER:-admin@ailab.local}" \
  LAB_LOGIN_PASS="${LAB_LOGIN_PASS:-}" \
    "${SCRIPT_DIR}/prepare-usb.sh" "${USB_DIR}" >/dev/null
  # Clear dummy key so tailscaled stays up cleanly in NeedsLogin state during offline QA.
  awk 'index($0, "TS_AUTHKEY=") == 1 { print "TS_AUTHKEY="; next } { print }' \
    "${USB_DIR}/kit/.env" > "${USB_DIR}/kit/.env.tmp"
  mv "${USB_DIR}/kit/.env.tmp" "${USB_DIR}/kit/.env"
fi

echo "[qa] Step 2: Creating fresh openSUSE (${DISTRO}) Lima VM (${VM_NAME}) with read-only /mnt/usb..."
cat > "${LIMA_YAML}" <<EOF
minimumLimaVersion: 1.1.0
base:
  - ${LIMA_IMAGE_TEMPLATE}
cpus: 2
memory: 2GiB
disk: 15GiB
mounts:
  - location: "${USB_DIR}"
    mountPoint: "/mnt/usb"
    writable: false
portForwards:
  - guestIP: "127.0.0.1"
    guestPort: 80
    hostIP: "127.0.0.1"
    hostPort: 18080
  - guestIP: "127.0.0.1"
    guestPort: 8080
    hostIP: "127.0.0.1"
    hostPort: 18080
  - guestIP: "127.0.0.1"
    guestPort: 9119
    hostIP: "127.0.0.1"
    hostPort: 9119
  - guestIP: "127.0.0.1"
    guestPort: 5678
    hostIP: "127.0.0.1"
    hostPort: 5678
  - guestIP: "127.0.0.1"
    guestPort: 8642
    hostIP: "127.0.0.1"
    hostPort: 8642
EOF

limactl start --name="${VM_NAME}" --tty=false "${LIMA_YAML}"

echo "[qa] Step 3: Confirming bare openSUSE environment (no Docker preinstalled)..."
limactl shell --workdir / "${VM_NAME}" -- bash -lc 'cat /etc/os-release | grep -E "^(NAME|VERSION)="; ! command -v docker >/dev/null 2>&1 && echo "Confirmed: Docker is not preinstalled."'

echo "[qa] Step 4: Running bash /mnt/usb/unwrap.sh inside openSUSE VM (${MODE} mode)..."
if [[ "${MODE}" == "offline" ]]; then
  limactl shell --workdir / "${VM_NAME}" -- env AI_LAB_OFFLINE_QA=1 AI_LAB_ASSUME_YES=1 bash /mnt/usb/unwrap.sh
else
  limactl shell --workdir / "${VM_NAME}" -- env AI_LAB_ASSUME_YES=1 bash /mnt/usb/unwrap.sh

  echo "[qa] Step 5: Verifying TS_AUTHKEY was scrubbed from ~/ai-lab/.env..."
  limactl shell --workdir / "${VM_NAME}" -- bash -lc '
    if grep -q "^TS_AUTHKEY=.\+" "$HOME/ai-lab/.env"; then
      echo "ERROR: TS_AUTHKEY was NOT scrubbed!" >&2
      exit 1
    fi
    echo "Confirmed: TS_AUTHKEY scrubbed from ~/ai-lab/.env."
  '

  echo "[qa] Step 6: Verifying cloud Hermes & n8n respond through local Caddy proxy..."
  limactl shell --workdir / "${VM_NAME}" -- bash -lc '
    curl -fsS -o /dev/null --max-time 10 http://127.0.0.1:9119/ && echo "Hermes UI (:9119) OK"
    curl -fsS -o /dev/null --max-time 10 http://127.0.0.1:5678/ && echo "n8n Studio (:5678) OK"
  '

  echo "[qa] Step 7: Testing VM reboot persistence (simulating ejected USB + host reboot)..."
  limactl stop "${VM_NAME}"
  limactl start "${VM_NAME}"
  limactl shell --workdir / "${VM_NAME}" -- bash -lc '
    for _ in $(seq 1 30); do
      state="$(sudo docker exec ai-lab-bridge-tailscale tailscale status --json 2>/dev/null \
        | sed -n "s/.*\"BackendState\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" | head -n1 || true)"
      if [[ "${state}" == "Running" ]]; then
        break
      fi
      sleep 2
    done
    [[ "${state}" == "Running" ]] || { echo "Tailscale did not reconnect after reboot (state=${state})" >&2; exit 1; }
    curl -fsS -o /dev/null --max-time 10 http://127.0.0.1:9119/
    curl -fsS -o /dev/null --max-time 10 http://127.0.0.1:5678/
    echo "Post-reboot persistence verified: Tailscale + Caddy + Hermes + n8n all online!"
  '
fi

echo
echo "============================================================"
echo "  QA PASSED on openSUSE (${DISTRO}) — mode: ${MODE}"
echo "============================================================"
if [[ "${KEEP_VM}" == "true" ]]; then
  echo "VM '${VM_NAME}' is still running for manual browser testing:"
  echo "  Launchpad:  http://localhost:18080"
  echo "  Hermes UI:  http://localhost:9119"
  echo "  n8n Studio: http://localhost:5678"
  echo "  Hermes API: http://localhost:8642/v1"
  echo
  echo "When finished, clean up with:"
  echo "  ./usb-kit/qa-suse-vm.sh --cleanup"
fi
