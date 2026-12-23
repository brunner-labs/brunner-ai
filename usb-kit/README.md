# USB Gift Kit — Local Docker Bridge to Cloud AI Lab

Deliver your already-running cloud AI Lab on a thumbdrive with **Docker as the single host prerequisite**.

Instead of installing Tailscale directly onto the recipient's operating system (avoiding any host VPN, DNS, or firewall changes—especially helpful on **openSUSE**), this kit runs a lightweight **3-container Docker bridge** (`tailscale` + `caddy` + `nginx` URL rewriter for n8n forms/SSE) bound strictly to `127.0.0.1`:

```text
Recipient's Browser (Host OS — zero VPN/DNS/firewall changes)
  ├── http://localhost          ──▶ Caddy Launchpad (bookmarks & quick start)
  ├── http://localhost:9119     ──▶ Caddy ──[userspace WireGuard]──▶ https://<lab>.ts.net (Hermes UI)
  ├── http://localhost:5678     ──▶ nginx (sub_filter) ──▶ Caddy ──▶ https://<lab>.ts.net:8443 (n8n + Forms)
  └── http://localhost:8642/v1  ──▶ Caddy ──[userspace WireGuard]──▶ https://<lab>.ts.net:8642/v1 (Hermes API)
```

---

## 1. Builder Checklist (Before Wrapping the USB Drive)

### 1.1 Pre-Warm the Cloud Lab
Confirm your OCI cloud lab is running cleanly so Day 1 "just works":
- First boot (or **Actions → Lab Maintain & Upgrade → `sync-config`**) automatically creates the n8n owner account (`admin@ailab.local`), seeds the `Hermes Agent API`, `OpenRouter`, and `OpenRouter Account` credentials, imports all 7 starter workflows, and pre-publishes the 4 interactive AI forms (`/form/model-arena`, `/form/roundtable`, `/form/photo-id`, `/form/summarizer`).
- Verify via **Actions → Lab Maintain & Upgrade → `status`** that both containers (`hermes-agent`, `n8n`), Tailscale Serve routes, and persistent `/mnt/data/tailscale` state are healthy.
- *(Optional)* Start a short chat or drop a custom welcome note in Hermes.

### 1.2 Add `tag:operator` to Tailscale Access Controls
In **Tailscale Admin Console → Access Controls**, add a least-privilege `tag:operator` tag so the USB bridge container can reach **only** `tag:ai-lab` (and nothing else on your tailnet):

```jsonc
{
  "tagOwners": {
    "tag:ai-lab": ["autogroup:admin", "tag:ai-lab", "tag:ci"],
    "tag:ci": ["autogroup:admin", "tag:ci"],
    "tag:operator": ["autogroup:admin"]
  },
  "grants": [
    {
      "src": ["autogroup:member", "tag:operator"],
      "dst": ["tag:ai-lab"],
      "ip": ["*"]
    },
    {
      "src": ["tag:ci"],
      "dst": ["tag:ai-lab"],
      "ip": ["tcp:22"]
    }
  ]
}
```

### 1.3 Generate a Single-Use Scoped Auth Key
In **Tailscale Admin Console → Settings → Keys → Generate auth key**:
- **Reusable:** Off *(single-use—once `unwrap.sh` enrolls the container, the key on the USB is burned)*
- **Ephemeral:** Off *(keeps the node persistent across reboots)*
- **Pre-authorized:** On
- **Tags:** `tag:operator` *(tagged nodes automatically have key expiry disabled)*
- **Expiration:** ~14 days *(long enough to cover gift delivery)*

> **Security rule:** Never place `TS_OAUTH_SECRET`, `OPENROUTER_API_KEY`, or OCI credentials on the USB drive—only the single-use `tag:operator` auth key and the lab's `.ts.net` hostname.

### 1.4 Prepare the Thumbdrive
Plug in a FAT32/exFAT USB thumbdrive and run the builder helper from the repo root:

```bash
./usb-kit/prepare-usb.sh /Volumes/YOUR_USB_NAME
# Or on Linux:
./usb-kit/prepare-usb.sh /run/media/$USER/YOUR_USB_NAME
```

The script prompts for your cloud lab's MagicDNS FQDN (`<hostname>.<tailnet>.ts.net`), the single-use auth key, an optional custom holiday greeting, and an optional private **Lab Sign-In card** (`LAB_LOGIN_USER`, default `admin@ailab.local`, and hidden `LAB_LOGIN_PASS` — stamped only onto the USB's `127.0.0.1` Launchpad with Show/Copy buttons, never committed to git; press Enter to omit). It also copies `FAQ.md` (start/stop reference), `docs/USER-GUIDE.md`, `docs/OPERATOR-GUIDE.md`, `docs/EXPERIMENTS.md`, and backup copies of the starter workflows from `app/n8n-workflows/` onto the USB drive (which `unwrap.sh` copies into `~/ai-lab/` so they stay available after ejecting the thumbdrive).

### 1.5 Optional: Publish the QR-Code Gift Landing Page (GitHub Pages)
To print a QR code on the greeting card that opens a clean mobile & desktop explanation of the gift (`site/index.html`):
1. In your GitHub repo, go to **Settings → Pages → Build and deployment → Source** and choose **GitHub Actions**.
2. Run **Actions → Deploy Gift Landing Page (GitHub Pages)** (or merge to `main`). GitHub will display your live HTTPS URL (`https://<owner>.github.io/<repo>/`).
3. *(Optional)* Personalize the greeting strictly via URL parameters (so no personal names are ever committed to git), then turn that URL into a QR code:
   ```text
   https://<owner>.github.io/<repo>/?to=Dad&note=Happy+Holidays!+Plug+in+the+USB+when+ready.
   ```

### 1.6 Pre-Delivery QA in a Clean openSUSE VM (macOS via Lima)
If you have [Lima](https://lima-vm.io/) (`limactl`, e.g. from Colima) installed on macOS, you can validate the entire `zypper` → Docker → Tailscale → Caddy → Launchpad flow in a disposable openSUSE Leap or Tumbleweed VM with a simulated read-only USB mount:

```bash
# Offline smoke test (no Tailscale key needed; verifies zypper, Docker, userspace Tailscale, Caddyfile & Launchpad):
./usb-kit/qa-suse-vm.sh
./usb-kit/qa-suse-vm.sh --distro tumbleweed

# Full live E2E test against your cloud lab (use an EPHEMERAL tag:operator key so it auto-cleans up!):
# Optionally pass LAB_LOGIN_PASS (and LAB_LOGIN_USER, default admin@ailab.local) to preview the private Launchpad sign-in card.
TS_FQDN="ai-lab.tail12345.ts.net" TS_AUTHKEY="tskey-auth-ephemeral..." LAB_LOGIN_PASS="YourLabPassword1" \
  ./usb-kit/qa-suse-vm.sh --live --keep

# Clean up any kept QA VM when done:
./usb-kit/qa-suse-vm.sh --cleanup
```

With `--keep`, Lima forwards the VM's ports to your Mac (`http://localhost:18080`, `:9119`, `:5678`) so you can click through Hermes and n8n in your real browser before handing off the thumbdrive.

---

## 2. Recipient Experience (Day 1 — openSUSE / Linux)

1. Plug in the USB drive, open a terminal in that folder, and run:
   ```bash
   bash unwrap.sh
   ```
   *(Running via `bash unwrap.sh` works even when Linux mounts FAT32/exFAT thumbdrives with `noexec`.)*
2. `unwrap.sh` will:
   - Install Docker via `zypper` on openSUSE (or `apt`/`dnf`/`pacman` on other distros) if not already installed—handling first-run permissions so **no reboot or re-login is needed**.
   - Copy the bridge kit off the USB into `~/ai-lab`.
   - Start the `tailscale` + `caddy` + `n8n-rewrite` (`nginx`) containers (`restart: unless-stopped`) on a private Docker bridge network, choosing `http://localhost` (or `http://localhost:8080` if port 80 is busy).
   - Copy `~/ai-lab/FAQ.md` (plain-English start/stop commands) and offline guides to disk.
   - Scrub the one-time `TS_AUTHKEY` from `~/ai-lab/.env` as soon as the container's Tailscale state is saved.
   - Verify end-to-end connectivity to Hermes and open the Launchpad in the browser.
3. Eject the thumbdrive—the bridge persists in `~/ai-lab` and reconnects automatically after reboots.

---

## 3. Day 2: Porting to a Local-Only Stack (`local/`)

Because Day 1 already installed Docker, moving to a **100% local stack** (running Hermes Agent + n8n directly on his machine instead of OCI) takes just a few minutes:

### Option A: Fresh Local Stack
1. Stop the cloud bridge so ports `9119`, `5678`, and `8642` are free:
   ```bash
   cd ~/ai-lab && docker compose down
   ```
2. Clone this repository (see [docs/DEV-ENVIRONMENT.md](../docs/DEV-ENVIRONMENT.md)) and start the local stack from [local/README.md](../local/README.md):
   ```bash
   cd local
   ./init.sh
   # Add OPENROUTER_API_KEY to local/.env, then re-sync:
   ./init.sh
   docker compose up -d
   ```
3. Notice the URLs stay **identical** to Day 1:
   - Hermes Web UI: `http://localhost:9119`
   - n8n Automations: `http://localhost:5678`
   - Hermes API: `http://localhost:8642/v1`

### Option B: Migrate Existing Cloud Data (`/mnt/data`) to Local
If he has built workflows, memories, or skills on the cloud server and wants to bring them over:
1. Run **Actions → Lab Maintain & Upgrade → `backup`** on GitHub to create a fresh tarball under `/mnt/data/backups/` on the OCI VM.
2. Copy the latest backup archive from the cloud VM (over Tailscale SSH as an admin) to his machine.
3. Extract `hermes/`, `n8n/`, and `workspace/` into `local/data/hermes/`, `local/data/n8n/`, and `local/data/workspace/` inside the cloned repo, set `N8N_ENCRYPTION_KEY` in `local/.env` to match the cloud lab's key (so saved n8n credentials decrypt cleanly), run `./init.sh`, and start with `docker compose up -d`.
4. To return to the cloud bridge anytime, stop `local/` (`docker compose down`) and restart `~/ai-lab` (`docker compose up -d`).
