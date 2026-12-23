# Local All-in-Docker Variant

Run the exact same **Hermes Agent + Hermes Web UI + n8n + OpenRouter** stack locally on macOS, Linux, Windows (WSL2), a home mini-PC, or a Proxmox Docker LXC—with an optional **Tailscale sidecar** for private MagicDNS HTTPS access.

All runtime state (`local/data/`) and secrets (`local/.env`) are gitignored so nothing sensitive can be committed.

---

## 1. Quick Start (Localhost Mode — 2 Minutes)

```bash
cd local

# 1. Initialize local/.env (auto-generates random keys) and local/data/
./init.sh

# 2. Add your OpenRouter API key to local/.env (free account works with openrouter/free)
#    OPENROUTER_API_KEY=sk-or-v1-...
#    Then re-sync Hermes config:
./init.sh

# 3. Start Hermes Agent and n8n
docker compose up -d

# 4. Auto-seed n8n owner (optional), Hermes/OpenRouter credentials, and all 7 starter workflows
./seed-n8n.sh
```

Open your apps locally:

| App | Local URL |
| --- | --- |
| **Hermes Web UI** | `http://localhost:9119` |
| **n8n Workflows** | `http://localhost:5678` |
| **Hermes OpenAI-Compatible API** | `http://localhost:8642/v1` (or `http://hermes-agent:8642/v1` from inside n8n) |

### Wire n8n to Hermes Agent & OpenRouter (Automated!)
1. Optionally set `N8N_OWNER_EMAIL` and `N8N_OWNER_PASSWORD` in `local/.env` (or complete n8n's owner setup screen once at `http://localhost:5678`).
2. Run `./seed-n8n.sh` — it automatically seeds the `Hermes Agent API`, `OpenRouter`, and `OpenRouter Account` credentials and imports all **7 pre-wired starter workflows** from `app/n8n-workflows/`.
3. Open n8n (`http://localhost:5678`), pick any starter workflow (e.g., **Hermes Agent Starter**) and click **Execute** — or open any of the 4 pre-published AI forms directly (`http://localhost:5678/form/model-arena`, `/form/roundtable`, `/form/photo-id`, `/form/summarizer`)!

---

## 2. Optional Tailscale Sidecar Mode (Private HTTPS on Your Tailnet)

Enable the built-in `tailscale` Docker profile to expose the local stack privately over Tailscale HTTPS—no open router ports, no `/dev/net/tun` required (uses userspace networking so it works on macOS, Windows, Linux, and unprivileged Proxmox LXCs).

1. Ensure **MagicDNS** and **HTTPS Certificates** are enabled in your **Tailscale Admin Console → DNS**.
2. In `local/.env`, set `TS_AUTHKEY`:
   - **Recommended (non-expiring OAuth secret):**
     ```env
     TS_AUTHKEY=tskey-client-XXXX?ephemeral=false&preauthorized=true
     TS_EXTRA_ARGS=--advertise-tags=tag:ai-lab
     ```
   - **Or a standard reusable auth key:**
     ```env
     TS_AUTHKEY=tskey-auth-XXXX
     TS_EXTRA_ARGS=
     ```
3. Start the stack with the `tailscale` profile:
   ```bash
   docker compose --profile tailscale up -d
   ```
4. Look up the sidecar's MagicDNS address:
   ```bash
   docker exec ai-lab-tailscale tailscale status
   ```
5. Update the URL & proxy variables in `local/.env` to match your `<hostname>.<tailnet>.ts.net` address (see comments in `.env.example`), then run:
   ```bash
   ./init.sh
   docker compose --profile tailscale up -d
   ```

Your private tailnet URLs (matching the OCI cloud layout):
- **Hermes Web UI:** `https://<hostname>.<tailnet>.ts.net`
- **n8n:** `https://<hostname>.<tailnet>.ts.net:8443`
- **Hermes API:** `https://<hostname>.<tailnet>.ts.net:8642/v1`

*(Optional: If you only want Tailscale access and don't need localhost ports bound, you can still keep `BIND_ADDRESS=127.0.0.1` so nothing listens on your LAN IP.)*

---

## 3. Changing Models, Upgrading & Backups

- **Switch OpenRouter model:** Edit `OPENROUTER_MODEL` in `local/.env` (default: `openrouter/free`), run `./init.sh`, then `docker compose up -d` (or add `--profile tailscale`).
- **Upgrade containers:**
  ```bash
  docker compose pull && docker compose up -d
  # Or with Tailscale sidecar:
  docker compose --profile tailscale pull && docker compose --profile tailscale up -d
  ```
- **Back up all local data:** Copy or archive `local/data/` (stop containers first with `docker compose down` for a clean SQLite snapshot).
- **Linux UID/GID note:** On Linux hosts where your user ID isn't `1000`, set `LOCAL_UID=$(id -u)` and `LOCAL_GID=$(id -g)` in `local/.env` (and ensure `local/data/n8n` is owned by UID `1000` for n8n's `node` user).
