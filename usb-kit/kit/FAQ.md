# Private AI Lab Bridge — Quick Start, Stop & FAQ

Your AI Lab bridge is installed permanently in `~/ai-lab` on this computer (you can safely keep the USB drive tucked away). It runs completely inside Docker with zero changes to your system VPN, Wi-Fi, or firewall, and automatically reconnects whenever you restart your computer.

---

## Everyday Commands

Open a terminal and run any of these:

| What you want to do | Command |
| --- | --- |
| **Start the AI Lab bridge** | `cd ~/ai-lab && docker compose up -d` |
| **Stop the AI Lab bridge** | `cd ~/ai-lab && docker compose down` |
| **Restart the bridge** | `cd ~/ai-lab && docker compose restart` |
| **Check if everything is running** | `cd ~/ai-lab && docker compose ps` |
| **View recent logs (troubleshooting)** | `cd ~/ai-lab && docker compose logs --tail=50` |

---

## Your Local Bookmarks

Once the bridge is running, open these in any web browser on this computer:

- **AI Lab Launchpad (Home):** `http://localhost` *(or `http://localhost:8080` if port 80 was already in use)*
- **Hermes Agent Web UI:** `http://localhost:9119`
- **n8n Automations:** `http://localhost:5678`
- **1-Click AI Forms:**
  - AI Model Arena: `http://localhost:5678/form/model-arena`
  - 3-Persona Roundtable: `http://localhost:5678/form/roundtable`
  - Photo Identifier: `http://localhost:5678/form/photo-id`
  - Article Summarizer: `http://localhost:5678/form/summarizer`
- **Hermes Local API Bridge:** `http://localhost:8642/v1`

---

## Frequently Asked Questions

### Does the bridge start automatically after a reboot?
**Yes.** All bridge containers use `restart: unless-stopped`, so as long as Docker starts on boot (`sudo systemctl enable docker`, already enabled by `unwrap.sh`), your AI Lab reconnects on its own.

### What if I stop the bridge (`docker compose down`)?
Stopping the bridge only pauses the connection on **this computer**. Your cloud AI Lab server (memories, skills, workflows, and 75 GB disk) keeps running safely in the cloud. Start it again anytime with `cd ~/ai-lab && docker compose up -d`.

### `http://localhost` says "Unable to connect" — what should I check?
1. Make sure Docker is running:
   ```bash
   sudo systemctl start docker
   ```
2. Start the bridge and check container status:
   ```bash
   cd ~/ai-lab && docker compose up -d && docker compose ps
   ```
   All 3 containers (`ai-lab-bridge-tailscale`, `ai-lab-bridge-caddy`, `ai-lab-bridge-n8n-rewrite`) should show **Up**.
3. If port 80 was busy when you ran `unwrap.sh`, try `http://localhost:8080` instead.

### How do I access Tailscale or OpenRouter directly (e.g., from my phone)?
Everything on this computer works out of the box through the local bridge—no extra logins required. When you want direct access on other devices:
- **Tailscale:** Once your GitHub account is added to the **brunner-labs** GitHub organization (`https://github.com/brunner-labs`), sign into Tailscale (`https://login.tailscale.com` or the Tailscale mobile app) using **Sign in with GitHub**.
- **OpenRouter:** You will also be added to the **brunner-labs** OpenRouter organization using that same GitHub account—sign in at `https://openrouter.ai` with GitHub to browse models and check credits.

### Where are the guides and starter workflows saved?
Everything from the USB drive was copied locally so you don't need the thumbdrive plugged in:
- Guides: `~/ai-lab/docs/`
- Starter n8n workflows: `~/ai-lab/starter-workflows/`
- This FAQ: `~/ai-lab/FAQ.md`
- Full GitHub repository & docs: https://github.com/brunner-labs/brunner-ai
