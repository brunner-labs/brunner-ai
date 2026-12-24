#!/usr/bin/env bash
set -euo pipefail

# Builder helper: stamps out a ready-to-gift AI Lab bridge onto a USB thumbdrive
# (or any target directory) without storing secrets or personal messages in git.
#
# Usage:
#   ./usb-kit/prepare-usb.sh /Volumes/MY_USB
#   ./usb-kit/prepare-usb.sh /tmp/test-usb-kit

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_DIR="${1:-}"

if [[ -z "${TARGET_DIR}" ]]; then
  echo "Usage: $0 <target-usb-mount-or-directory>" >&2
  echo "Example (macOS): $0 /Volumes/AI-LAB" >&2
  echo "Example (Linux): $0 /run/media/$USER/AI-LAB" >&2
  exit 1
fi

echo "=== Prepare AI Lab Gift USB Drive ==="
echo "Target directory: ${TARGET_DIR}"
echo

# 1. Collect cloud lab MagicDNS FQDN
if [[ -z "${TS_FQDN:-}" ]]; then
  read -r -p "Cloud AI Lab Tailscale FQDN (e.g. ai-lab.tail12345.ts.net): " TS_FQDN
fi
# Strip accidental https:// or trailing slash
TS_FQDN="${TS_FQDN#https://}"
TS_FQDN="${TS_FQDN#http://}"
TS_FQDN="${TS_FQDN%/}"

if [[ -z "${TS_FQDN}" || "${TS_FQDN}" != *.ts.net ]]; then
  echo "Warning: '${TS_FQDN}' does not end with .ts.net—double-check your Tailscale MagicDNS name." >&2
fi

# 2. Collect single-use Tailscale auth key (scoped to tag:operator)
if [[ -z "${TS_AUTHKEY:-}" ]]; then
  read -r -s -p "Single-use Tailscale auth key (tskey-auth-...): " TS_AUTHKEY
  echo
fi

if [[ -z "${TS_AUTHKEY}" ]]; then
  echo "Error: TS_AUTHKEY cannot be empty." >&2
  exit 1
fi

if [[ "${TS_AUTHKEY}" == tskey-client-* ]]; then
  echo "WARNING: That looks like an OAuth client secret (tskey-client-*)." >&2
  echo "For a USB drive, prefer a single-use, pre-authorized auth key (tskey-auth-*) tagged tag:operator." >&2
  read -r -p "Continue anyway? [y/N]: " confirm
  if [[ "${confirm}" != "y" && "${confirm}" != "Y" ]]; then
    exit 1
  fi
fi

# 3. Optional customization (kept strictly on the USB drive, never committed)
if [[ -z "${TS_BRIDGE_HOSTNAME:-}" ]]; then
  read -r -p "Bridge node name on tailnet [ai-lab-bridge]: " TS_BRIDGE_HOSTNAME
  TS_BRIDGE_HOSTNAME="${TS_BRIDGE_HOSTNAME:-ai-lab-bridge}"
fi

if [[ -z "${GIFT_HEADING:-}" ]]; then
  read -r -p 'Launchpad heading [Merry Christmas! — Welcome to Your AI Lab!]: ' GIFT_HEADING
  GIFT_HEADING="${GIFT_HEADING:-Merry Christmas! — Welcome to Your AI Lab!}"
fi

if [[ -z "${GIFT_MESSAGE:-}" ]]; then
  read -r -p "Launchpad subtitle (Enter for default): " GIFT_MESSAGE
  GIFT_MESSAGE="${GIFT_MESSAGE:-Your private cloud server is online and connected over an encrypted tunnel inside Docker. Zero changes to your system VPN or firewall—everything is right here on localhost.}"
fi

# 4. Optional private sign-in card on http://localhost Launchpad (never committed to git)
if [[ -z "${LAB_LOGIN_USER+x}" ]]; then
  read -r -p "Hermes & n8n login username [admin@ailab.local]: " LAB_LOGIN_USER
  LAB_LOGIN_USER="${LAB_LOGIN_USER:-admin@ailab.local}"
fi

if [[ -z "${LAB_LOGIN_PASS+x}" ]]; then
  read -r -s -p "Hermes & n8n login password for private Launchpad card (Enter to omit): " LAB_LOGIN_PASS
  echo
fi

# Escape HTML special characters for safe embedding in index.html
escape_html() {
  printf '%s' "$1" \
    | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g' -e "s/'/\&\#39;/g"
}

HEADING_ESC="$(escape_html "${GIFT_HEADING}")"
MESSAGE_ESC="$(escape_html "${GIFT_MESSAGE}")"
LOGIN_USER_ESC="$(escape_html "${LAB_LOGIN_USER:-admin@ailab.local}")"
LOGIN_PASS_ESC="$(escape_html "${LAB_LOGIN_PASS:-}")"

# Escape replacement delimiter (|) and ampersand (&) for sed
escape_sed() {
  printf '%s' "$1" | sed -e 's/[\\|&]/\\&/g'
}

mkdir -p "${TARGET_DIR}/kit/launchpad" "${TARGET_DIR}/docs" "${TARGET_DIR}/starter-workflows"

cp "${SCRIPT_DIR}/unwrap.sh" "${TARGET_DIR}/unwrap.sh"
cp "${SCRIPT_DIR}/kit/docker-compose.yml" "${TARGET_DIR}/kit/docker-compose.yml"
cp "${SCRIPT_DIR}/kit/Caddyfile" "${TARGET_DIR}/kit/Caddyfile"
cp "${SCRIPT_DIR}/kit/n8n-rewrite.conf.template" "${TARGET_DIR}/kit/n8n-rewrite.conf.template"
cp "${SCRIPT_DIR}/kit/FAQ.md" "${TARGET_DIR}/kit/FAQ.md"
cp "${SCRIPT_DIR}/kit/FAQ.md" "${TARGET_DIR}/FAQ.md"

# Bundle offline operator docs and starter n8n workflows onto the USB drive.
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
for doc in USER-GUIDE.md OPERATOR-GUIDE.md EXPERIMENTS.md; do
  if [[ -f "${REPO_ROOT}/docs/${doc}" ]]; then
    cp "${REPO_ROOT}/docs/${doc}" "${TARGET_DIR}/docs/${doc}"
  fi
done
if [[ -d "${REPO_ROOT}/app/n8n-workflows" ]]; then
  cp -f "${REPO_ROOT}/app/n8n-workflows/"*.json "${TARGET_DIR}/starter-workflows/" 2>/dev/null || true
fi

# Stamp the custom heading, message, and optional private login card into the USB's launchpad HTML
sed \
  -e "s|__GIFT_HEADING__|$(escape_sed "${HEADING_ESC}")|g" \
  -e "s|__GIFT_MESSAGE__|$(escape_sed "${MESSAGE_ESC}")|g" \
  -e "s|__LAB_LOGIN_USER__|$(escape_sed "${LOGIN_USER_ESC}")|g" \
  -e "s|__LAB_LOGIN_PASS__|$(escape_sed "${LOGIN_PASS_ESC}")|g" \
  "${SCRIPT_DIR}/kit/launchpad/index.html" > "${TARGET_DIR}/kit/launchpad/index.html"

cat > "${TARGET_DIR}/kit/.env" <<EOF
TS_FQDN=${TS_FQDN}
TS_AUTHKEY=${TS_AUTHKEY}
TS_BRIDGE_HOSTNAME=${TS_BRIDGE_HOSTNAME}
LAUNCHPAD_PORT=80
HERMES_WEB_PORT=9119
N8N_PORT=5678
HERMES_API_PORT=8642
TAILSCALE_IMAGE_TAG=latest
CADDY_IMAGE_TAG=2-alpine
NGINX_IMAGE_TAG=alpine
EOF

# Files on the portable USB drive must be readable by whatever user plugs it in
# on the target computer (different UID than the builder). unwrap.sh immediately
# installs the local copy in ~/ai-lab/.env as 0600 owned by the target user and
# scrubs TS_AUTHKEY once connected.
chmod 644 "${TARGET_DIR}/kit/.env" 2>/dev/null || true
chmod 755 "${TARGET_DIR}/unwrap.sh" 2>/dev/null || true

cat > "${TARGET_DIR}/README.txt" <<'EOF'
======================================================
  Merry Christmas! — Your Private Cloud AI Lab
======================================================

How to unwrap on Linux (openSUSE, Ubuntu, Fedora, Arch):

  1. Open a terminal in this USB drive folder
     (right-click inside the folder -> "Open Terminal Here",
     or cd to the USB mount path).

  2. Run:

       bash unwrap.sh

What it does:
  - Ensures Docker is installed (the only host prerequisite).
  - Starts a private Tailscale + Caddy + nginx bridge strictly
    inside Docker (no changes to your system VPN, DNS, or firewall).
  - Opens your AI Lab Launchpad at http://localhost!
  - Copies everything to ~/ai-lab (including FAQ.md for everyday
    start/stop commands) so you can eject this USB drive as soon
    as it finishes.
EOF

chmod -R a+rX "${TARGET_DIR}" 2>/dev/null || true

echo
echo "Done! Gift kit written to: ${TARGET_DIR}"
echo "Contents:"
ls -la "${TARGET_DIR}"
echo
echo "Next steps:"
echo "  1. Verify your Tailscale ACL grants 'tag:operator' -> 'tag:ai-lab'."
echo "  2. Safely eject the USB drive—and Merry Christmas!"
