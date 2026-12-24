#!/usr/bin/env bash
set -euo pipefail

# Seeds the local n8n container (ai-lab-n8n) after `docker compose up -d`:
# 1. Optionally creates the initial n8n owner account if N8N_OWNER_EMAIL & N8N_OWNER_PASSWORD are set.
# 2. Imports/updates Hermes Agent API + OpenRouter credentials from local/.env.
# 3. Imports the 7 pre-wired starter workflows once (pass --force-workflows to re-import).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${SCRIPT_DIR}/.env"
MARKER="${SCRIPT_DIR}/data/n8n/.starter-workflows-seeded"
CONTAINER="ai-lab-n8n"
FORCE_WORKFLOWS="${1:-}"

if [[ ! -f "${ENV_FILE}" ]]; then
  echo "[seed-n8n] Missing ${ENV_FILE}. Run ./init.sh first." >&2
  exit 1
fi

read_env_val() {
  local key="$1"
  local default="${2:-}"
  local val
  val="$(awk -v k="${key}" 'index($0, k "=") == 1 { print substr($0, length(k) + 2); exit }' "${ENV_FILE}")"
  if [[ -n "${val}" ]]; then
    printf '%s' "${val}"
  else
    printf '%s' "${default}"
  fi
}

N8N_PORT="$(read_env_val N8N_PORT "5678")"
HERMES_API_KEY="$(read_env_val HERMES_API_KEY "")"
OPENROUTER_API_KEY="$(read_env_val OPENROUTER_API_KEY "")"
N8N_OWNER_EMAIL="$(read_env_val N8N_OWNER_EMAIL "admin@ailab.local")"
N8N_OWNER_PASSWORD="$(read_env_val N8N_OWNER_PASSWORD "")"
if [[ -z "${N8N_OWNER_PASSWORD}" ]]; then
  N8N_OWNER_PASSWORD="$(read_env_val HERMES_DASHBOARD_PASSWORD "")"
fi
N8N_OWNER_FIRST_NAME="$(read_env_val N8N_OWNER_FIRST_NAME "Lab")"
N8N_OWNER_LAST_NAME="$(read_env_val N8N_OWNER_LAST_NAME "Owner")"
N8N_URL="http://127.0.0.1:${N8N_PORT}"

echo "[seed-n8n] Waiting for ${CONTAINER} on ${N8N_URL}/healthz/readiness..."
ready=false
for _ in $(seq 1 45); do
  if curl -fsS --max-time 3 "${N8N_URL}/healthz/readiness" >/dev/null 2>&1; then
    ready=true
    break
  fi
  sleep 2
done
if [[ "${ready}" != "true" ]]; then
  echo "[seed-n8n] n8n did not respond on ${N8N_URL}/healthz/readiness. Start it first with: docker compose up -d" >&2
  exit 1
fi

check_show_setup() {
  curl -fsS --max-time 5 "${N8N_URL}/rest/settings" 2>/dev/null \
    | docker exec -i -u node "${CONTAINER}" node -e '
        let buf = "";
        process.stdin.on("data", c => buf += c);
        process.stdin.on("end", () => {
          try {
            const j = JSON.parse(buf);
            const um = (j && (j.data?.userManagement || j.userManagement)) || {};
            if (um.showSetupOnFirstLoad === true || um.isInstanceOwnerSetUp === false) {
              console.log("true");
            } else if (um.showSetupOnFirstLoad === false || um.isInstanceOwnerSetUp === true) {
              console.log("false");
            } else {
              console.log("unknown");
            }
          } catch (_) {
            console.log("unknown");
          }
        });
      '
}

show_setup="unknown"
for _ in $(seq 1 15); do
  show_setup="$(check_show_setup)"
  if [[ "${show_setup}" == "true" || "${show_setup}" == "false" ]]; then
    break
  fi
  sleep 2
done

if [[ "${show_setup}" == "true" ]]; then
  if [[ -n "${N8N_OWNER_EMAIL}" && -n "${N8N_OWNER_PASSWORD}" ]]; then
    echo "[seed-n8n] Creating initial n8n owner account..."
    payload="$(EMAIL="${N8N_OWNER_EMAIL}" \
      PW="${N8N_OWNER_PASSWORD}" \
      FIRST="${N8N_OWNER_FIRST_NAME}" \
      LAST="${N8N_OWNER_LAST_NAME}" \
      docker exec -u node -e EMAIL -e PW -e FIRST -e LAST \
      "${CONTAINER}" node -e 'console.log(JSON.stringify({email:process.env.EMAIL,password:process.env.PW,firstName:process.env.FIRST,lastName:process.env.LAST}))')"
    resp_file="$(umask 077 && mktemp)"
    trap 'rm -f "${resp_file}"' EXIT
    http_code="$(printf '%s' "${payload}" | curl -sS -o "${resp_file}" -w '%{http_code}' --max-time 15 \
      -X POST "${N8N_URL}/rest/owner/setup" \
      -H "Content-Type: application/json" \
      --data-binary @- || echo "000")"
    if [[ "${http_code}" == "200" || "${http_code}" == "201" ]]; then
      echo "[seed-n8n] Created n8n owner account cleanly."
      sleep 2
      show_setup="$(check_show_setup)"
    else
      echo "[seed-n8n] Error: /rest/owner/setup returned HTTP ${http_code}: $(cat "${resp_file}")" >&2
      echo "[seed-n8n] (n8n passwords require 8+ chars, at least 1 uppercase letter, and 1 number.)" >&2
      exit 1
    fi
  else
    echo "[seed-n8n] n8n owner account not set up yet."
    echo "  -> Either create your owner account at ${N8N_URL} or set N8N_OWNER_EMAIL & N8N_OWNER_PASSWORD in local/.env, then re-run ./seed-n8n.sh."
    exit 0
  fi
fi

if [[ "${show_setup}" != "false" ]]; then
  echo "[seed-n8n] Could not confirm n8n owner setup status (${show_setup})." >&2
  exit 1
fi

if [[ -n "${HERMES_API_KEY}" || -n "${OPENROUTER_API_KEY}" ]]; then
  echo "[seed-n8n] Syncing Hermes & OpenRouter credentials into ${CONTAINER}..."
  HERMES_KEY_IN="${HERMES_API_KEY}" \
  OPENROUTER_KEY_IN="${OPENROUTER_API_KEY}" \
  docker exec -u node -e HERMES_KEY_IN -e OPENROUTER_KEY_IN \
    "${CONTAINER}" node -e '
      const fs = require("fs");
      const os = require("os");
      const path = require("path");
      const { execFileSync } = require("child_process");
      const creds = [];
      const hk = (process.env.HERMES_KEY_IN || "").trim();
      const ok = (process.env.OPENROUTER_KEY_IN || "").trim();
      if (hk) {
        creds.push({ id: "ailabcredhermes1", name: "Hermes Agent API", type: "httpHeaderAuth", data: { name: "Authorization", value: "Bearer " + hk } });
      }
      if (ok) {
        creds.push({ id: "ailabcredorhdr01", name: "OpenRouter", type: "httpHeaderAuth", data: { name: "Authorization", value: "Bearer " + ok } });
        creds.push({ id: "ailabcredorapi01", name: "OpenRouter Account", type: "openRouterApi", data: { apiKey: ok } });
      }
      const dir = fs.mkdtempSync(path.join(os.tmpdir(), "n8n-seed-"));
      const file = path.join(dir, "creds.json");
      try {
        fs.writeFileSync(file, JSON.stringify(creds), { mode: 0o600 });
        execFileSync("n8n", ["import:credentials", "--input=" + file], { stdio: "inherit" });
      } finally {
        fs.rmSync(dir, { recursive: true, force: true });
      }
    '
  echo "[seed-n8n] Credentials synced cleanly."
fi

if [[ ! -f "${MARKER}" || "${FORCE_WORKFLOWS}" == "--force-workflows" ]]; then
  echo "[seed-n8n] Importing 7 pre-wired starter workflows into ${CONTAINER}..."
  docker exec -u node "${CONTAINER}" n8n import:workflow --separate --input=/templates
  echo "[seed-n8n] Publishing on-demand form workflows (model-arena, roundtable, photo-id, summarizer)..."
  for wf_id in ailabwf000000002 ailabwf000000005 ailabwf000000006 ailabwf000000007; do
    docker exec -u node "${CONTAINER}" n8n publish:workflow --id="${wf_id}" >/dev/null 2>&1 \
      || docker exec -u node "${CONTAINER}" n8n update:workflow --id="${wf_id}" --active=true >/dev/null 2>&1 \
      || echo "[seed-n8n] Warning: could not auto-publish ${wf_id} (can be published in n8n UI)."
  done
  echo "[seed-n8n] Restarting ${CONTAINER} to activate live /form/* routes..."
  docker restart "${CONTAINER}" >/dev/null
  touch "${MARKER}"
  echo "[seed-n8n] Starter workflows imported and form links published!"
else
  echo "[seed-n8n] Starter workflows already seeded (run './seed-n8n.sh --force-workflows' to re-import)."
fi
