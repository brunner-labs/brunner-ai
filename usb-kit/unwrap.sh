#!/usr/bin/env bash
set -euo pipefail

# Festive bootstrap script for the Private Cloud AI Lab local Docker bridge.
# - Only host prerequisite: Docker (auto-installs on openSUSE and common Linux distros).
# - Shows exact privileged (sudo) commands and asks for confirmation before running them
#   (pass --yes or AI_LAB_ASSUME_YES=1 for unattended QA runs).
# - Runs Tailscale + Caddy + nginx strictly inside isolated Docker containers (zero host VPN/DNS changes).
# - Copies everything to ~/ai-lab so the USB thumbdrive can be safely ejected right after setup.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KIT_SRC="${SCRIPT_DIR}/kit"
INSTALL_DIR="${AI_LAB_DIR:-$HOME/ai-lab}"
ASSUME_YES="${AI_LAB_ASSUME_YES:-0}"

for arg in "$@"; do
  case "${arg}" in
    -y|--yes)
      ASSUME_YES=1
      ;;
    -h|--help)
      echo "Usage: bash unwrap.sh [--yes]"
      echo "  -y, --yes   Skip interactive confirmation prompts before sudo commands"
      exit 0
      ;;
  esac
done

# Colors (disabled automatically if stdout is not a TTY)
if [[ -t 1 ]]; then
  RED='\033[0;31m'
  GREEN='\033[0;32m'
  YELLOW='\033[1;33m'
  BLUE='\033[0;34m'
  CYAN='\033[0;36m'
  BOLD='\033[1m'
  RESET='\033[0m'
else
  RED='' GREEN='' YELLOW='' BLUE='' CYAN='' BOLD='' RESET=''
fi

info()  { printf "${CYAN}[*]${RESET} %s\n" "$*"; }
ok()    { printf "${GREEN}[+]${RESET} %s\n" "$*"; }
warn()  { printf "${YELLOW}[!]${RESET} %s\n" "$*"; }
error() { printf "${RED}[x]${RESET} %s\n" "$*" >&2; }

# Display the exact sudo command(s) about to be executed and require explicit
# confirmation from the user (unless --yes / AI_LAB_ASSUME_YES=1 is set).
confirm_privileged() {
  local title="$1"
  shift
  local note=""
  if [[ "${1:-}" == "--note" ]]; then
    note="$2"
    shift 2
  fi

  printf "\n"
  warn "Privileged action required: ${title}"
  if [[ -n "${note}" ]]; then
    printf "    %s\n" "${note}"
  fi
  printf "    The following command(s) will be run with sudo:\n"
  local cmd
  for cmd in "$@"; do
    printf "      ${BOLD}%s${RESET}\n" "${cmd}"
  done

  if [[ "${ASSUME_YES}" == "1" ]]; then
    info "Auto-confirmed (--yes / AI_LAB_ASSUME_YES=1)."
    return 0
  fi

  local reply=""
  printf "\n"
  if [[ -r /dev/tty ]]; then
    read -r -p "Proceed with these sudo command(s)? [y/N]: " reply </dev/tty || true
  elif [[ -t 0 ]]; then
    read -r -p "Proceed with these sudo command(s)? [y/N]: " reply || true
  else
    error "Interactive terminal required to confirm privileged sudo commands (or re-run with --yes)."
    exit 1
  fi
  case "${reply}" in
    y|Y|yes|YES)
      return 0
      ;;
    *)
      error "Aborted before running privileged commands."
      echo "You can inspect and run the command(s) above manually, then re-run: bash unwrap.sh" >&2
      exit 1
      ;;
  esac
}

print_banner() {
  printf "\n"
  printf "%b            *%b\n" "${GREEN}" "${RESET}"
  printf "%b           / \\%b\n" "${GREEN}" "${RESET}"
  printf "%b          /%bo%b  \\%b\n" "${GREEN}" "${RED}" "${GREEN}" "${RESET}"
  printf "%b         /   %b*%b \\%b      %bMerry Christmas!%b\n" "${GREEN}" "${YELLOW}" "${GREEN}" "${RESET}" "${BOLD}" "${RESET}"
  printf "%b        / %bo%b     \\%b     Unwrapping your Private Cloud AI Lab...\n" "${GREEN}" "${BLUE}" "${GREEN}" "${RESET}"
  printf "%b       /    %bo%b  %b*%b \\%b    (Hermes Agent + n8n + OpenRouter)\n" "${GREEN}" "${RED}" "${GREEN}" "${YELLOW}" "${GREEN}" "${RESET}"
  printf "%b      /___________\\%b\n" "${GREEN}" "${RESET}"
  printf "%b           |||%b\n" "${YELLOW}" "${RESET}"
  printf "\n"
}

port_in_use() {
  local port="$1"
  if command -v ss >/dev/null 2>&1; then
    ss -H -ltn "sport = :${port}" 2>/dev/null | grep -q .
    return $?
  elif command -v lsof >/dev/null 2>&1; then
    lsof -iTCP:"${port}" -sTCP:LISTEN >/dev/null 2>&1
    return $?
  else
    (echo >/dev/tcp/127.0.0.1/"${port}") >/dev/null 2>&1
    return $?
  fi
}

install_docker() {
  if command -v docker >/dev/null 2>&1; then
    ok "Docker is already installed."
    return 0
  fi

  local distro_id=""
  local distro_like=""
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    source /etc/os-release
    distro_id="${ID:-}"
    distro_like="${ID_LIKE:-}"
  fi

  local distro_label=""
  local install_cmds=()
  local distro_kind=""
  case "${distro_id} ${distro_like}" in
    *suse*|*opensuse*|*sles*)
      distro_kind="suse"
      distro_label="openSUSE / SUSE"
      install_cmds=(
        "sudo zypper --non-interactive refresh"
        "sudo zypper --non-interactive install docker docker-compose"
      )
      ;;
    *ubuntu*|*debian*)
      distro_kind="debian"
      distro_label="Debian / Ubuntu"
      install_cmds=("curl -fsSL https://get.docker.com | sudo sh")
      ;;
    *fedora*|*rhel*|*centos*)
      distro_kind="fedora"
      distro_label="Fedora / RHEL"
      install_cmds=("sudo dnf install -y docker docker-compose-plugin")
      ;;
    *arch*)
      distro_kind="arch"
      distro_label="Arch Linux"
      install_cmds=("sudo pacman -S --needed --noconfirm docker docker-compose")
      ;;
    *)
      if [[ "$(uname -s)" == "Darwin" ]]; then
        error "Please install Docker Desktop (or OrbStack/Colima) on macOS, then re-run: bash unwrap.sh"
        exit 1
      fi
      distro_kind="other"
      distro_label="Linux"
      install_cmds=("curl -fsSL https://get.docker.com | sudo sh")
      ;;
  esac

  local planned_cmds=("${install_cmds[@]}")
  if command -v systemctl >/dev/null 2>&1; then
    planned_cmds+=("sudo systemctl enable --now docker")
  fi
  if [[ -n "${USER:-}" ]]; then
    planned_cmds+=("sudo usermod -aG docker ${USER}")
  fi

  info "Docker is the one prerequisite (${distro_label})."
  confirm_privileged "Install Docker, enable the service, and add '${USER:-your user}' to the docker group" \
    "${planned_cmds[@]}"

  case "${distro_kind}" in
    suse)
      sudo zypper --non-interactive refresh
      sudo zypper --non-interactive install docker docker-compose
      ;;
    debian|other)
      curl -fsSL https://get.docker.com | sudo sh
      ;;
    fedora)
      if ! sudo dnf install -y docker docker-compose-plugin; then
        confirm_privileged "Fallback Docker install via official get.docker.com script" \
          "curl -fsSL https://get.docker.com | sudo sh"
        curl -fsSL https://get.docker.com | sudo sh
      fi
      ;;
    arch)
      sudo pacman -S --needed --noconfirm docker docker-compose
      ;;
  esac

  if command -v systemctl >/dev/null 2>&1; then
    sudo systemctl enable --now docker
  fi

  if [[ -n "${USER:-}" ]] && getent group docker >/dev/null 2>&1; then
    if ! id -nG "${USER}" | tr ' ' '\n' | grep -qx docker; then
      sudo usermod -aG docker "${USER}" || true
      warn "Added ${USER} to the 'docker' group (takes effect for future shells after re-login; continuing now without rebooting!)."
    fi
  fi
  ok "Docker is installed and running."
}

detect_docker_cmd() {
  DOCKER_PREFIX=()
  if docker info >/dev/null 2>&1; then
    DOCKER_PREFIX=(docker)
  else
    # Check whether the Docker daemon needs to be started first (no sudo needed to query systemd).
    if command -v systemctl >/dev/null 2>&1 && ! systemctl is-active --quiet docker 2>/dev/null; then
      confirm_privileged "Start and enable the Docker daemon" \
        "sudo systemctl enable --now docker"
      sudo systemctl enable --now docker
    fi

    # Retry without sudo in case the user already belongs to the docker group.
    if docker info >/dev/null 2>&1; then
      DOCKER_PREFIX=(docker)
    else
      confirm_privileged "Run Docker Compose with sudo for this first-time setup" \
        --note "Your current shell doesn't have direct Docker socket access yet (new docker group membership applies after re-login)." \
        "sudo docker info" \
        "sudo docker compose pull" \
        "sudo docker compose up -d --remove-orphans" \
        "sudo docker exec ai-lab-bridge-tailscale tailscale status --json"
      if sudo docker info >/dev/null 2>&1; then
        DOCKER_PREFIX=(sudo docker)
      else
        error "Docker daemon is not responding. Start Docker and re-run: bash unwrap.sh"
        exit 1
      fi
    fi
  fi

  if "${DOCKER_PREFIX[@]}" compose version >/dev/null 2>&1; then
    COMPOSE_CMD=("${DOCKER_PREFIX[@]}" compose)
  elif command -v docker-compose >/dev/null 2>&1; then
    if [[ "${DOCKER_PREFIX[0]}" == "sudo" ]]; then
      COMPOSE_CMD=(sudo docker-compose)
    else
      COMPOSE_CMD=(docker-compose)
    fi
  else
    error "Neither 'docker compose' nor 'docker-compose' was found."
    error "On openSUSE, run: sudo zypper install docker-compose"
    exit 1
  fi
}

render_launchpad_ports() {
  local html_file="$1"
  local hermes_port="$2"
  local n8n_port="$3"
  local api_port="$4"
  local tmp_file="${html_file}.tmp"

  sed \
    -e "s|__HERMES_WEB_PORT__|${hermes_port}|g" \
    -e "s|__N8N_PORT__|${n8n_port}|g" \
    -e "s|__HERMES_API_PORT__|${api_port}|g" \
    -e "s|__GIFT_HEADING__|Merry Christmas — Welcome to Your AI Lab|g" \
    -e "s|__GIFT_MESSAGE__|Your private cloud server is online and connected over an encrypted tunnel inside Docker. Zero changes to your system VPN or firewall—everything is right here on localhost.|g" \
    -e "s|__LAB_LOGIN_USER__|admin@ailab.local|g" \
    -e "s|__LAB_LOGIN_PASS__||g" \
    "${html_file}" > "${tmp_file}"
  mv "${tmp_file}" "${html_file}"
}

get_env_var() {
  local env_file="$1"
  local key="$2"
  local default_val="$3"
  local val
  val="$(awk -v k="${key}" 'index($0, k "=") == 1 { print substr($0, length(k) + 2); exit }' "${env_file}")"
  if [[ -n "${val}" ]]; then
    printf '%s' "${val}"
  else
    printf '%s' "${default_val}"
  fi
}

set_env_var() {
  local env_file="$1"
  local key="$2"
  local val="$3"
  local tmp_file="${env_file}.tmp"

  if grep -q "^${key}=" "${env_file}"; then
    awk -v k="${key}" -v v="${val}" '
      index($0, k "=") == 1 { print k "=" v; next }
      { print }
    ' "${env_file}" > "${tmp_file}"
  else
    cat "${env_file}" > "${tmp_file}"
    printf "%s=%s\n" "${key}" "${val}" >> "${tmp_file}"
  fi
  mv "${tmp_file}" "${env_file}"
  chmod 600 "${env_file}" 2>/dev/null || true
}

main() {
  print_banner

  if [[ ! -d "${KIT_SRC}" || ! -f "${KIT_SRC}/docker-compose.yml" ]]; then
    error "Missing kit/ directory next to unwrap.sh (${KIT_SRC})."
    exit 1
  fi

  if [[ ! -f "${KIT_SRC}/.env" ]]; then
    error "Missing kit/.env. The gift builder needs to run prepare-usb.sh first!"
    exit 1
  fi

  install_docker
  detect_docker_cmd

  info "Copying AI Lab bridge files to ${INSTALL_DIR}..."
  mkdir -p "${INSTALL_DIR}/state/tailscale" "${INSTALL_DIR}/launchpad"
  cp "${KIT_SRC}/docker-compose.yml" "${INSTALL_DIR}/docker-compose.yml"
  cp "${KIT_SRC}/Caddyfile" "${INSTALL_DIR}/Caddyfile"
  cp "${KIT_SRC}/n8n-rewrite.conf.template" "${INSTALL_DIR}/n8n-rewrite.conf.template"
  cp "${KIT_SRC}/launchpad/index.html" "${INSTALL_DIR}/launchpad/index.html"
  if [[ -f "${KIT_SRC}/FAQ.md" ]]; then
    cp "${KIT_SRC}/FAQ.md" "${INSTALL_DIR}/FAQ.md"
  fi

  # Also preserve bundled offline docs and starter workflows after ejecting the USB drive.
  if [[ -d "${SCRIPT_DIR}/docs" ]]; then
    mkdir -p "${INSTALL_DIR}/docs"
    cp -rf "${SCRIPT_DIR}/docs/." "${INSTALL_DIR}/docs/"
  fi
  if [[ -d "${SCRIPT_DIR}/starter-workflows" ]]; then
    mkdir -p "${INSTALL_DIR}/starter-workflows"
    cp -rf "${SCRIPT_DIR}/starter-workflows/." "${INSTALL_DIR}/starter-workflows/"
  fi

  # Preserve an existing enrolled state if re-running, otherwise copy fresh .env from USB.
  if [[ -f "${INSTALL_DIR}/.env" && -f "${INSTALL_DIR}/state/tailscale/tailscaled.state" ]]; then
    info "Existing enrolled bridge detected in ${INSTALL_DIR}; keeping existing .env and Tailscale state."
  else
    cp "${KIT_SRC}/.env" "${INSTALL_DIR}/.env"
    chmod 600 "${INSTALL_DIR}/.env" 2>/dev/null || true
  fi

  LAUNCHPAD_PORT="$(get_env_var "${INSTALL_DIR}/.env" "LAUNCHPAD_PORT" "80")"
  HERMES_WEB_PORT="$(get_env_var "${INSTALL_DIR}/.env" "HERMES_WEB_PORT" "9119")"
  N8N_PORT="$(get_env_var "${INSTALL_DIR}/.env" "N8N_PORT" "5678")"
  HERMES_API_PORT="$(get_env_var "${INSTALL_DIR}/.env" "HERMES_API_PORT" "8642")"

  # If port 80 is busy on the host (and not already our own container), fall back cleanly to 8080.
  if [[ "${LAUNCHPAD_PORT}" == "80" ]] && port_in_use 80; then
    if ! "${DOCKER_PREFIX[@]}" ps --format '{{.Names}}' | grep -qx 'ai-lab-bridge-caddy'; then
      warn "Port 80 is already in use on this machine—using http://localhost:8080 for the Launchpad instead."
      LAUNCHPAD_PORT="8080"
      set_env_var "${INSTALL_DIR}/.env" "LAUNCHPAD_PORT" "${LAUNCHPAD_PORT}"
    fi
  fi

  render_launchpad_ports "${INSTALL_DIR}/launchpad/index.html" "${HERMES_WEB_PORT}" "${N8N_PORT}" "${HERMES_API_PORT}"

  info "Pulling lightweight container images (Tailscale + Caddy + nginx)..."
  (cd "${INSTALL_DIR}" && "${COMPOSE_CMD[@]}" pull --quiet || "${COMPOSE_CMD[@]}" pull)

  info "Starting your private AI Lab bridge in Docker..."
  (cd "${INSTALL_DIR}" && "${COMPOSE_CMD[@]}" up -d --remove-orphans)

  local launchpad_url="http://localhost"
  if [[ "${LAUNCHPAD_PORT}" != "80" ]]; then
    launchpad_url="http://localhost:${LAUNCHPAD_PORT}"
  fi

  if [[ "${AI_LAB_OFFLINE_QA:-0}" == "1" ]]; then
    info "Offline QA mode: verifying userspace Tailscale daemon, Caddyfile validation, and local Launchpad..."
    local qa_ts_state=""
    for _ in $(seq 1 20); do
      qa_ts_state="$("${DOCKER_PREFIX[@]}" exec ai-lab-bridge-tailscale tailscale status --json 2>/dev/null \
        | sed -n 's/.*"BackendState"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1 || true)"
      if [[ -n "${qa_ts_state}" ]]; then
        break
      fi
      sleep 2
    done
    if [[ -z "${qa_ts_state}" ]]; then
      error "Offline QA failed: tailscaled inside container did not respond."
      "${DOCKER_PREFIX[@]}" logs ai-lab-bridge-tailscale || true
      exit 1
    fi
    ok "Tailscale container booted cleanly (BackendState=${qa_ts_state})."

    "${DOCKER_PREFIX[@]}" exec ai-lab-bridge-caddy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null
    ok "Caddyfile validated cleanly inside Caddy container."

    "${DOCKER_PREFIX[@]}" exec ai-lab-bridge-n8n-rewrite nginx -t >/dev/null 2>&1
    ok "nginx n8n URL-rewrite config validated cleanly inside nginx container."

    local lp_ok=false
    for _ in $(seq 1 15); do
      if curl -fsS --max-time 4 "http://127.0.0.1:${LAUNCHPAD_PORT}/" | grep -q "Hermes Agent Web UI"; then
        lp_ok=true
        break
      fi
      sleep 1
    done
    if [[ "${lp_ok}" != "true" ]]; then
      error "Offline QA failed: Launchpad did not respond on http://127.0.0.1:${LAUNCHPAD_PORT}/"
      "${DOCKER_PREFIX[@]}" logs ai-lab-bridge-caddy || true
      exit 1
    fi
    ok "Launchpad is live and verified at ${launchpad_url}!"
    return 0
  fi

  info "Establishing encrypted WireGuard tunnel to your cloud AI Lab..."
  local ts_state="Starting"
  for _ in $(seq 1 45); do
    ts_state="$("${DOCKER_PREFIX[@]}" exec ai-lab-bridge-tailscale tailscale status --json 2>/dev/null \
      | sed -n 's/.*"BackendState"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1 || true)"
    if [[ "${ts_state}" == "Running" ]]; then
      break
    fi
    sleep 2
  done

  if [[ "${ts_state}" != "Running" ]]; then
    error "Tailscale bridge container did not reach 'Running' state (current: ${ts_state:-unknown})."
    error "Inspect logs with: ${DOCKER_PREFIX[*]} logs ai-lab-bridge-tailscale"
    exit 1
  fi
  ok "Encrypted tunnel is connected!"

  # Scrub one-time TS_AUTHKEY from ~/ai-lab/.env now that node state is persisted.
  if grep -q '^TS_AUTHKEY=.\+' "${INSTALL_DIR}/.env"; then
    set_env_var "${INSTALL_DIR}/.env" "TS_AUTHKEY" ""
    ok "Scrubbed one-time enrollment key from ${INSTALL_DIR}/.env (future reboots use persisted container state)."
  fi

  # Quick health check on the local launchpad & cloud Hermes bridge
  if command -v curl >/dev/null 2>&1; then
    info "Verifying end-to-end connection to your cloud AI Lab..."
    local reached=false
    local http_code=""
    for _ in $(seq 1 15); do
      http_code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 4 "http://127.0.0.1:${HERMES_WEB_PORT}/" 2>/dev/null || echo "000")"
      case "${http_code}" in
        200|301|302|401|403)
          reached=true
          break
          ;;
      esac
      sleep 2
    done
    if [[ "${reached}" == "true" ]]; then
      ok "Cloud Hermes Agent Web UI is reachable at http://localhost:${HERMES_WEB_PORT} (HTTP ${http_code})!"
    else
      warn "Tunnel is up, but Hermes UI did not respond yet (last HTTP ${http_code}). Give it a few seconds and refresh ${launchpad_url}."
    fi
  fi

  printf "\n"
  printf "${GREEN}${BOLD}============================================================${RESET}\n"
  printf "${GREEN}${BOLD}   All unwrapped! Your Private AI Lab is ready to explore   ${RESET}\n"
  printf "${GREEN}${BOLD}============================================================${RESET}\n"
  printf "\n"
  printf "  ${BOLD}Launchpad:${RESET}    ${CYAN}%s${RESET}\n" "${launchpad_url}"
  printf "  ${BOLD}Hermes UI:${RESET}    ${CYAN}http://localhost:%s${RESET}\n" "${HERMES_WEB_PORT}"
  printf "  ${BOLD}n8n Studio:${RESET}   ${CYAN}http://localhost:%s${RESET}\n" "${N8N_PORT}"
  printf "  ${BOLD}Hermes API:${RESET}   ${CYAN}http://localhost:%s/v1${RESET}\n" "${HERMES_API_PORT}"
  printf "\n"
  printf "  Installed in: ${BOLD}%s${RESET} (start/stop FAQ saved at ${BOLD}%s/FAQ.md${RESET})\n" "${INSTALL_DIR}" "${INSTALL_DIR}"
  printf "  You can safely eject the USB thumbdrive now.\n"
  printf "\n"

  # Open the launchpad in the default browser if a graphical session is active
  if [[ -n "${DISPLAY:-}" || -n "${WAYLAND_DISPLAY:-}" ]]; then
    if command -v xdg-open >/dev/null 2>&1; then
      nohup xdg-open "${launchpad_url}" >/dev/null 2>&1 &
    fi
  elif [[ "$(uname -s)" == "Darwin" ]] && command -v open >/dev/null 2>&1; then
    open "${launchpad_url}" >/dev/null 2>&1 || true
  fi
}

main "$@"
