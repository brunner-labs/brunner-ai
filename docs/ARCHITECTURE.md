# Architecture & Design Guide: How Everything Works (and Why)

This document explains **every component in this repository**, **what it does**, and **why it was designed this way**. It is written as a learning companion—whether you are studying cloud Infrastructure as Code (IaC), Docker networking, zero-trust VPNs, or self-hosted AI agents.

---

## 1. The Big Picture (How a Request Travels)

When you open Hermes Web UI or n8n and send a prompt, your request travels through five clean, isolated layers:

```mermaid
flowchart TB
  subgraph Client["Your Computer (Two Ways to Connect)"]
    Browser["Web Browser"]
    Bridge["Optional USB Bridge (Docker: Tailscale + Caddy + nginx)<br/>http://localhost -> 127.0.0.1:9119 / :5678"]
    HostTS["Or Direct Tailscale App<br/>https://<node>.ts.net / :8443"]
  end

  subgraph Tunnel["Private Zero-Trust Network"]
    WG["Tailscale WireGuard Mesh<br/>(Encrypted peer-to-peer; zero public ports)"]
  end

  subgraph Cloud["OCI Always Free ARM VM (Ubuntu 24.04, 1 OCPU, 6 GB RAM)"]
    Serve["Tailscale Serve (Host TLS Proxy)<br/>:443 -> 127.0.0.1:9120<br/>:8443 -> 127.0.0.1:5678<br/>:8642 -> 127.0.0.1:8642"]
    subgraph Docker["Private Docker Bridge (ai-lab-net)"]
      Agent["hermes-agent (:9120 Webapp + :8642 API + Gateway)"]
      N8N["n8n (:5678 Workflows)"]
    end
    Disk["75 GB Persistent Block Volume (/mnt/data)<br/>hermes/ • n8n/ • tailscale/ • workspace/ • config/ • backups/"]
  end

  OR["OpenRouter API (HTTPS)<br/>Routes to openrouter/free or any paid model"]
  TG["Optional Telegram API<br/>(Outbound polling only)"]

  Browser --> Bridge --> WG
  Browser --> HostTS --> WG
  WG --> Serve
  Serve --> Agent
  Serve --> N8N
  N8N -->|"http://hermes-agent:8642/v1"| Agent
  Agent --> OR
  N8N --> OR
  Agent -.-> TG
  Agent --> Disk
  N8N --> Disk
```

### Why Each Tool Is Here
| Component | What It Does | Why We Chose It |
| --- | --- | --- |
| **OCI Always Free ARM** | Hosts the cloud Linux VM + 75 GB persistent disk + S3 state storage | Generous free tier (2 Ampere A1 OCPUs, 12 GB RAM, 200 GB block storage, 20 GB Object Storage total across a tenancy)—\$0/month hosting. |
| **OpenTofu** | Provisions OCI networking, VM, and persistent volume declaratively | Open-source Terraform fork with **native client-side state encryption** (critical for encrypted state in OCI Object Storage). |
| **GitHub Actions** | Runs OpenTofu and day-2 maintenance remotely | Zero local CLI setup required; provides audit history, serialized locking (`concurrency`), and 1-click upgrades/key rotations from a browser. |
| **Tailscale** | Private WireGuard VPN + MagicDNS + automatic HTTPS (`tailscale serve`) + SSH | Eliminates public firewall openings, manual TLS certs, and SSH key management—access is tied directly to GitHub org identity and ACL tags. |
| **Docker Compose** | Runs Hermes Agent (with built-in Gateway Webapp) and n8n cleanly on one VM | Isolates runtimes (Python + Node.js), pins memory limits, simplifies upgrades (`docker compose pull && up -d`), and makes OCI vs. `local/` nearly identical. |
| **Hermes Agent** | Persistent autonomous AI agent with memory, skills, API server, Web UI, and gateway | Unlike stateless chat wrappers, Hermes keeps long-term memory and reusable `SKILL.md` skills on `/mnt/data/hermes`. |
| **OpenRouter** | Single OpenAI-compatible API gateway to dozens of AI models | Avoids vendor lock-in; provides `openrouter/free` (zero-cost tool-calling router) out of the box plus easy spend caps when adding credits later. |
| **n8n** | Visual workflow & automation builder | Gives non-programmers and tinkerers a drag-and-drop canvas for forms, schedules, RSS digests, vision prompts, and chaining Hermes with external APIs. |

---

## 2. Cloud Infrastructure (`infra/`) — What & Why

### 2.1 Resource Sizing & OCI Always Free Quota Math
OCI Always Free provides **2 OCPUs, 12 GB RAM, and 200 GB of total block storage** across your tenancy. This repo was sized specifically to coexist alongside an existing 1 OCPU / 6 GB RAM / 75 GB instance:
- **Existing VM:** 1 OCPU, 6 GB RAM, 75 GB disk
- **This AI Lab (`infra/variables.tf`):** 1 OCPU, 6 GB RAM, **50 GB** boot disk + **75 GB** persistent data disk
- **Total:** 2 OCPU / 12 GB RAM and `75 + 50 + 75 = 200 GB` (right at the Always Free limits)

### 2.2 Why a Public Subnet with Zero Open TCP Ports (`infra/network.tf`)
At first glance, putting the VM in a "public subnet" with `assign_public_ip = true` might look less secure than a private subnet. Here is why it is done this way on OCI Always Free:
- The VM needs **outbound** internet access (Ubuntu security updates, Docker Hub pulls, OpenRouter API calls, Tailscale control plane).
- On OCI, a **NAT Gateway** (needed for outbound internet from a private subnet) is **not** included in Always Free and incurs hourly charges. An **Internet Gateway** + ephemeral public IP *is* free.
- To make that completely private, `oci_core_security_list.lab` allows **zero inbound TCP ports** (no port 22, 80, 443, 5678, 8642, or 9120). Only Path MTU ICMP and optional UDP `41641` (WireGuard encrypted peering, which silently drops all unauthenticated packets) are permitted inbound.
- **Result:** \$0 outbound internet, completely invisible to public port scanners.

### 2.3 Why Two Separate Disks & `prevent_destroy` (`infra/storage.tf`)
Separating the **50 GB boot disk** (`/`) from the **75 GB persistent block volume** (`/mnt/data`) is one of the most important cloud architecture patterns:
- **Disposable OS (`/`):** Ubuntu packages, Docker binaries, and a 2 GB swapfile live on the boot disk. If Ubuntu ever needs a fresh major upgrade or breaks, you can replace the entire VM in one click (`infra-apply.yml` with `replace_instance: true`).
- **Protected Data (`/mnt/data`):** `oci_core_volume.data` has `lifecycle { prevent_destroy = true }`. OpenTofu refuses to delete it even if you rebuild or destroy the VM. It also persists Tailscale's daemon state (`/mnt/data/tailscale` via a systemd drop-in for `tailscaled`), so OS-only boot-disk rebuilds automatically keep the exact same Tailscale machine ID, IP, and MagicDNS hostname with zero duplicate `-1` nodes.
- **Paravirtualized Attachment (`/dev/oracleoci/oraclevdb`):** OCI supports both `iscsi` and `paravirtualized` volume attachments. Paravirtualized volumes appear automatically inside Linux at a predictable path without configuring `iscsiadm` login scripts (all OCI block volumes are encrypted at rest by default; `is_pv_encryption_in_transit_enabled` is set to `false` to match standard instance defaults without requiring instance-level PV in-transit encryption).
- **Format-Only-If-Empty Safety (`app/scripts/ai-lab-bootstrap.sh`):** On boot, `ai-lab-bootstrap.sh` waits up to 300 seconds for `/dev/oracleoci/oraclevdb` (because OCI attaches block volumes *after* the instance begins booting!), checks `blkid`, and runs `mkfs.ext4` **only** if no filesystem exists. On a rebuilt VM, it sees the existing `ext4` filesystem, mounts it by UUID in `/etc/fstab` (with `nofail` so a missing disk never hangs boot), and brings all prior workflows and memories right back online.

### 2.4 Why `lifecycle { ignore_changes }` Exists on the VM (`infra/compute.tf`)
`oci_core_instance.lab` intentionally ignores changes to two fields:
1. `source_details[0].source_id` — Canonical regularly publishes refreshed Ubuntu 24.04 images. Without `ignore_changes`, the next `tofu apply` would see a newer image OCID and **destroy/recreate your running VM** unexpectedly!
2. `metadata["user_data"]` — Changing `OPENROUTER_API_KEY`, `OPENROUTER_MODEL`, or a starter workflow would otherwise change `cloud-init` and force a VM replacement.

Instead:
- **Day-2 config/secret/app updates** happen live in-place over Tailscale SSH (`lab-maintain.yml`) with ~20 seconds of container restart and zero VM rebuild.
- **Intentional OS rebuilds** use `infra-apply.yml` with `replace_instance: true` (`tofu apply -replace=oci_core_instance.lab`).

### 2.5 Why `cloud-init` Uses Single-Pass YAML + `base64gzip` (`infra/templates/cloud-init.yaml.tftpl`)
OCI limits instance `user_data` metadata to **32,768 bytes** (32 KB).
- Encoding each script and workflow with base64 *inside* YAML and then base64-encoding the whole file inflates size twice (`1.33 × 1.33 = 1.78×`) and prevents gzip from compressing repeated text.
- By placing non-secret UTF-8 files (`docker-compose.yml`, scripts, 7 JSON workflows, 3 Markdown skills) as plain YAML literal blocks (`content: |` via OpenTofu's `indent(6, chomp(...))`)—while keeping `encoding: b64` strictly for `bootstrap.env` secrets so arbitrary punctuation can never break YAML—outer `base64gzip()` compresses the entire payload in one pass down to **~25 KB** (~7 KB of headroom under OCI's 32 KB cap).
- An automated step in `.github/workflows/infra-plan.yml` verifies this size on every PR so future additions can never silently break OCI provisioning.

### 2.6 Why Encrypted S3 State + `concurrency` Locking (`infra/versions.tf`)
- **Why remote state?** GitHub Actions runners are destroyed at the end of every job, so OpenTofu's `.tfstate` cannot live on the runner—and it can *never* be committed to a public repository because state contains OCIDs, IPs, and cloud-init metadata.
- **Why OCI Object Storage S3 API?** OCI's 20 GB Always Free Object Storage speaks the Amazon S3 API (`endpoints = { s3 = "https://<ns>.compat.objectstorage.<region>.oraclecloud.com" }`), avoiding any extra cloud accounts. The bucket, namespace, and region are passed dynamically at `tofu init` time via an ephemeral `$RUNNER_TEMP/backend.hcl` so zero account details appear in git.
- **Why OpenTofu Native Encryption?** `encryption { key_provider "pbkdf2" ... method "aes_gcm" ... state { enforced = true } plan { enforced = true } }` encrypts state and plan bytes locally on the runner *before* uploading to OCI. Even if someone gained read access to the bucket, the state file is unreadable without `TOFU_STATE_ENCRYPTION_PASSPHRASE`.
- **Why GitHub `concurrency` groups?** OCI's S3-compatible API does not provide AWS DynamoDB state locking, so `infra-apply.yml` and `infra-destroy.yml` share `concurrency: { group: ai-lab-infra-state, cancel-in-progress: false }` to guarantee only one state mutation runs at a time.

---

## 3. Security & Networking Model (Public-Repo Design)

Building a personal cloud server inside a **public** GitHub repository requires deliberate guardrails:

1. **Secrets vs. Variables split:** Anything that identifies your account or grants access (OCIDs, region, Object Storage namespace/bucket, API keys, and even `TS_HOSTNAME`) is stored as a **GitHub Secret** so GitHub automatically masks it (`***`) in public Actions logs. Only generic knobs (`OPENROUTER_MODEL`, `LAB_TIMEZONE`, image tags, `AVAILABILITY_DOMAIN_INDEX`) live in **GitHub Variables**.
2. **Fork-PR secret isolation:** In `infra-plan.yml`, the `validate` job runs with **zero secrets** on all PRs (formatting, HCL validation, shell syntax, JSON checks, cloud-init 32 KB check). The `plan` job only runs when `github.event.pull_request.head.repo.full_name == github.repository` or on manual `workflow_dispatch`, so untrusted external forks can never touch production secrets.
3. **Sensitive OpenTofu outputs:** Every output in `infra/outputs.tf` containing an OCID or IP is marked `sensitive = true`, and `ai-lab-maintain.sh status --redact` omits Tailscale FQDNs when run in public CI logs.
4. **Loopback-only container ports (`127.0.0.1`):** Both containers in `app/docker-compose.yml` bind exclusively to `127.0.0.1` on the host. Nothing listens on the VM's public interface. `tailscale serve` terminates private WireGuard + Let's Encrypt TLS on the host (`:443`, `:8443`, `:8642`) and proxies to `127.0.0.1` with **Tailscale Funnel explicitly disabled**.
5. **Non-expiring OAuth + Secret Scrubbing:**
   - Standard Tailscale auth keys expire after at most 90 days. Using a Tailscale **OAuth Client Secret** (`tskey-client-...`) tagged `tag:ai-lab` and `tag:ci` never expires, so rebuilding the VM years later still works automatically, and the same OAuth client lets `lab-maintain.yml` spin up ephemeral CI nodes to connect via Tailscale SSH (zero raw SSH private keys in GitHub Secrets).
   - Both `ai-lab-bootstrap.sh` (on the cloud VM) and `usb-kit/unwrap.sh` (on the recipient's computer) **scrub enrollment keys from disk immediately** once Tailscale saves its persisted node state.
6. **Secret streaming over stdin (never CLI arguments):** When `lab-maintain.yml` syncs rotated keys over Tailscale SSH, it streams the payload over `stdin` into a `0600` tmpfs file (`/run/ai-lab-sync.env` in RAM) with a `trap 'rm -f ...' EXIT` cleanup—never passing secrets on the SSH command line where they could appear in process listings (`ps`) or logs.

---

## 4. Application Stack (`app/`) — How the Apps Fit Together

### 4.1 Container Layout & 6 GB RAM Budget (`app/docker-compose.yml`)
With 6 GB of RAM on the OCI VM, unconstrained Node.js or Python processes can trigger Linux's OOM killer. The stack budgets RAM explicitly and adds a **2 GB boot-disk swapfile** as a safety cushion:

| Component | Memory Budget | Port (Host Loopback) | Tailscale HTTPS Port | Persistent Mount |
| --- | --- | --- | --- | --- |
| Ubuntu + systemd + Docker + Tailscale | ~450 MB | — | Tailscale SSH | Boot disk (`/`) |
| `hermes-agent` (`gateway run`) | `mem_limit: 2560m` | `127.0.0.1:9120` (Webapp) + `127.0.0.1:8642` (API) | `:443` (Webapp) + `:8642` (API) | `/mnt/data/hermes:/opt/data` + `/mnt/data/workspace:/workspace` |
| `n8n` (with `NODE_OPTIONS=--max-old-space-size=1536`) | `mem_limit: 2g` | `127.0.0.1:5678` | `:8443` | `/mnt/data/n8n:/home/node/.n8n` + `/mnt/data/workspace:/workspace` + templates (ro) |

- **UID 1000 alignment:** Both n8n's `node` user and Hermes (`HERMES_UID=1000`, `HERMES_GID=1000`) run as UID/GID `1000`, matching Ubuntu's `ubuntu` user so host backups, scripts, and containers share `/mnt/data` without permission conflicts.
- **Why one unified `hermes-agent` container?** Hermes deprecated its standalone legacy `dashboard` (`:9119`) in favor of the built-in **Gateway Webapp** (`webapp.enabled: true` on `:9120`). Serving the Webapp, OpenAI-compatible API (`:8642`), and optional Telegram polling from a single `gateway run` process saves ~500 MB of duplicate Python runtime RAM on our 6 GB ARM VM and avoids SQLite contention between sibling containers.
- **Why `hermes-agent` uses `env_file` + Basic Auth instead of `HERMES_DASHBOARD_SESSION_TOKEN`:** In Hermes Agent's security model, setting `HERMES_DASHBOARD_SESSION_TOKEN` enables desktop-client token-only mode and disables browser sign-in. Instead, `render-config.sh` hashes `HERMES_DASHBOARD_PASSWORD` via Hermes's built-in `plugins.dashboard_auth.basic.hash_password` into `/mnt/data/hermes/.env` and injects it via Docker Compose `env_file` (preventing `$` characters in the scrypt hash from being mangled by Compose interpolation).

### 4.2 Non-Destructive Config Management (`app/scripts/render-config.sh`)
Hermes stores secrets in `/mnt/data/hermes/.env` and model/behavior settings in `/mnt/data/hermes/config.yaml`. If a user adds custom Hermes settings (new tools, gateways, or preferences) to `config.yaml`, overwriting the file on upgrade would lose their work.
- `render-config.sh` loads existing `/mnt/data/config/.env` values as defaults (so auto-generated tokens persist across reboots) and uses Python's `yaml.safe_load` / `safe_dump` to update **only** `model` (`provider`, `default`) and `webapp` (`enabled`, `host`, `port`, `public_url`) while leaving every other section of `config.yaml` untouched.
- Starter skills in `app/hermes-skills/ai-lab/` are copied with `cp -rn` (no-clobber) so user edits to starter skills are never overwritten on upgrade.

### 4.3 Why n8n Talks to `http://hermes-agent:8642/v1`
Because `n8n` and `hermes-agent` share the private Docker bridge network `ai-lab-net`, Docker's built-in DNS resolves `hermes-agent` directly inside the VM. Requests from n8n to Hermes never traverse the internet, never need TLS certificates between containers, and are authenticated with the shared `HERMES_API_KEY` Bearer token.
- Meanwhile, `N8N_PROXY_HOPS=1`, `N8N_PROTOCOL=https`, `N8N_HOST=${TS_FQDN}`, and `N8N_WEBHOOK_URL=https://${TS_FQDN}:8443/` tell n8n it sits behind one reverse proxy hop (Tailscale Serve), ensuring secure cookies and webhook/form URLs generate properly.
- **Shared `/workspace` folder:** Mounting `/mnt/data/workspace` at `/workspace` in both Hermes and n8n gives them a common drop-box (`inbox/` and `notes/`) that is also automatically included in `ai-lab-maintain.sh backup` snapshots.

### 4.4 Optional Telegram Gateway (Zero Open Ports)
Hermes's Telegram integration uses **outbound long-polling** to Telegram's API (`TELEGRAM_BOT_TOKEN`). Because the VM initiates the connection outbound, **no public webhook or Tailscale Funnel is needed**, and `TELEGRAM_ALLOWED_USERS` (numeric Telegram user IDs) ensures only authorized family members can talk to the bot.

---

## 5. GitHub Actions Workflows (`.github/workflows/`)

| Workflow | Trigger | Purpose & Key Design Choice |
| --- | --- | --- |
| `infra-plan.yml` | PRs (`infra/**`, `app/**`, `local/**`, `usb-kit/**`) + manual | Splits into secretless `validate` (runs on all PRs including forks) and `plan` (non-fork PRs & manual only) so secrets can never leak to external PRs. |
| `infra-apply.yml` | Push to `main` (`infra/**`) + manual | Serialized via `concurrency: ai-lab-infra-state`. Includes a `replace_instance` checkbox to rebuild the 50 GB OS boot disk while leaving the 75 GB persistent volume intact. |
| `infra-destroy.yml` | Manual only (`DESTROY-COMPUTE` guard) | Targets compute and networking explicitly so `oci_core_volume.data` (`prevent_destroy = true`) is preserved even during a full teardown. |
| `lab-maintain.yml` | Manual only (`production` environment) | Connects via `tailscale/github-action@v4` (`tag:ci`) over Tailscale SSH to run `sync-config-and-upgrade`, `sync-config`, `refresh-workflows`, `upgrade`, `backup`, `status` (redacted), `repair-serve`, or `reboot`. |
| `deploy-pages.yml` | Push to `main` (`site/**`) + manual | Publishes the responsive QR-code Gift Landing Page (`site/index.html`) to GitHub Pages. |

---

## 6. Three Deployment & Access Modes (`infra/` vs. `usb-kit/` vs. `local/`)

### 6.1 Cloud Server (`infra/` + `app/`)
Always-on OCI ARM VM accessed privately over Tailscale. Best when you want zero home hardware maintenance, 24/7 scheduled n8n briefings, and remote tech support via GitHub Actions.

### 6.2 USB Gift Bridge (`usb-kit/`)
Installing a system-wide VPN onto someone else's Linux desktop (especially openSUSE with Firewalld/NetworkManager/wicked) can disrupt corporate VPNs, DNS, or firewall rules. `usb-kit/` solves this cleanly:
- **3-container isolated bridge on a private Docker network (`bridge-net`):** `tailscale` (in zero-capability userspace mode via `TS_USERSPACE=true` + `TS_OUTBOUND_HTTP_PROXY_LISTEN=":1055"`, needing neither `NET_ADMIN` nor `/dev/net/tun`) + `caddy` (serves the Launchpad on `:80` and proxies Hermes on `:9119` / `:8642` and internal n8n on `:15678` via `HTTPS_PROXY=http://tailscale:1055`) + `nginx:alpine` (`n8n-rewrite` on `:5678`, using `sub_filter` + unbuffered SSE streaming so n8n's embedded cloud URLs and Form `Show Answer` screens work natively on `http://localhost:5678`). Running them independently on `bridge-net` (rather than `network_mode: service:tailscale`) also prevents Docker reboot startup races. Zero host VPN, DNS, or firewall changes—Docker is the single prerequisite.
- **Least-privilege `tag:operator` key:** The USB holds a single-use, pre-authorized key scoped *only* to reach `tag:ai-lab` (never your other tailnet devices or `TS_OAUTH_SECRET`), and `unwrap.sh` scrubs it from `~/ai-lab/.env` as soon as the container enrolls.
- **Caddy + nginx reverse proxy (`usb-kit/kit/Caddyfile` & `usb-kit/kit/n8n-rewrite.conf.template`):**
  - Routes upstream `https://<TS_FQDN>` requests through Tailscale's userspace outbound HTTP proxy (`HTTPS_PROXY=http://tailscale:1055`), which handles MagicDNS (`*.ts.net`), WireGuard transport, TLS, and WebSockets in userspace.
  - Strips the `Secure` attribute from `Set-Cookie` headers (`header_down Set-Cookie "(?i);[[:space:]]*Secure" ""`) so n8n and Hermes cookies work smoothly over `http://localhost:5678` and `http://localhost:9119`.
  - Exposes same-origin `/health/hermes` and `/health/n8n` (`/healthz`) routes on `:80` so the Launchpad displays live Online/Offline dots with zero browser CORS errors.
- **Disposable openSUSE QA (`usb-kit/qa-suse-vm.sh`):** Uses Lima on macOS to test `zypper` → Docker → Tailscale → Caddy → Launchpad on a fresh openSUSE Leap or Tumbleweed VM before handing off the thumbdrive.

### 6.3 Local All-in-Docker (`local/`)
Runs Hermes Agent (with built-in Gateway Webapp) and n8n directly on any laptop, mini-PC, NAS, or Proxmox LXC:
- Defaults to plain `http://localhost` (`N8N_SECURE_COOKIE=false`, `N8N_PROXY_HOPS=0`) so it works in 2 minutes with zero Tailscale account.
- Includes an optional **`--profile tailscale`** sidecar (`local/tailscale/serve.json`) configured with **`TS_USERSPACE=true`** so it works on macOS Docker Desktop, Windows WSL2, Linux, and unprivileged Proxmox LXCs without needing `/dev/net/tun` or kernel capabilities.
- Uses the exact same ports (`9119`, `5678`, `8642`) as the USB bridge, making Day 2 cloud-to-local migration seamless.

---

## 7. Complete File-by-File Map

### Infrastructure (`infra/`)
- `infra/versions.tf` — OpenTofu version constraints, `oracle/oci` provider, S3 backend compatibility flags, and native PBKDF2/AES-GCM state & plan encryption.
- `infra/variables.tf` — All typed & validated inputs (sensitive OCI/Tailscale/app secrets + tunable defaults like `openrouter/free`).
- `infra/data.tf` — Dynamic lookup of region Availability Domains and the latest full Canonical Ubuntu 24.04 ARM64 image.
- `infra/network.tf` — Isolated VCN, Internet Gateway, route table, zero-TCP-ingress security list, and public subnet.
- `infra/storage.tf` — 75 GB persistent block volume (`prevent_destroy = true`) and paravirtualized attachment (`/dev/oracleoci/oraclevdb`).
- `infra/guardrails.tf` — Tenancy-level OCI Always Free quota caps (2 Ampere A1 OCPUs, 12 GB RAM, 200 GB block storage) and \$1/month actual + forecast spend budget email alerts.
- `infra/compute.tf` — `VM.Standard.A1.Flex` instance, `fileset` packaging of workflows/skills, `base64gzip` cloud-init rendering, and `ignore_changes` guardrails.
- `infra/outputs.tf` — Sensitive OCID/IP outputs + non-identifying sizing summary.
- `infra/templates/cloud-init.yaml.tftpl` — First-boot OS setup (2 GB swapfile, unattended-upgrades, Docker Engine, Tailscale, `ai-lab.service`).

### Application Stack (`app/`)
- `app/docker-compose.yml` — Production ARM64 Compose stack (`hermes-agent` + `n8n`) on `ai-lab-net`.
- `app/scripts/ai-lab-bootstrap.sh` — Idempotent `systemd` boot script: waits for `/dev/oracleoci/oraclevdb`, formats only if empty, mounts `/mnt/data`, joins Tailscale + scrubs auth key, discovers MagicDNS FQDN, configures `tailscale serve`, and starts containers.
- `app/scripts/render-config.sh` — Non-destructive renderer for `/mnt/data/config/.env`, `/mnt/data/hermes/.env`, and `/mnt/data/hermes/config.yaml`.
- `app/scripts/ai-lab-maintain.sh` — Day-2 CLI (`status [--redact]`, `backup`, `sync-config`, `seed-n8n [--force-workflows]`, `upgrade`, `repair-serve`, `show-urls`).
- `app/n8n-workflows/*.json` — 7 pre-wired starter workflows (auto-imported on boot; 4 interactive forms pre-published with `Show Answer` completion screens).
- `app/hermes-skills/ai-lab/*/SKILL.md` — 3 pre-seeded Hermes procedural skills (`ai-lab-tutor`, `n8n-workflow-helper`, `daily-briefing`).

### Local, USB Delivery & Gift Landing Page (`local/`, `usb-kit/`, `site/`)
- `local/docker-compose.yml`, `local/.env.example`, `local/init.sh`, `local/seed-n8n.sh`, `local/tailscale/serve.json`, `local/README.md` — Self-contained local Docker stack with auto-generated secrets, n8n seeding, and optional userspace Tailscale sidecar.
- `usb-kit/prepare-usb.sh` — Builder script that stamps a custom greeting, optional private Launchpad sign-in card, single-use `tag:operator` key, start/stop `FAQ.md`, offline docs, and starter workflows onto a thumbdrive.
- `usb-kit/unwrap.sh` — Recipient one-command installer (`bash unwrap.sh`) for openSUSE and major Linux distros.
- `usb-kit/kit/` — 3-container zero-capability userspace `tailscale` + `caddy` + `nginx` (`n8n-rewrite.conf.template`) bridge on `bridge-net`, `Caddyfile`, start/stop `FAQ.md`, and interactive Launchpad HTML (`launchpad/index.html`).
- `usb-kit/qa-suse-vm.sh` — Automated Lima openSUSE Leap/Tumbleweed QA test harness for macOS.
- `site/index.html` — Mobile- and desktop-friendly Gift Landing Page deployed via GitHub Pages for printing as a QR code on a gift card.

### Documentation (`docs/`)
- `docs/USER-GUIDE.md` — Plain-English guide to everything you can do with Hermes Agent, OpenRouter, n8n, `/workspace`, and Telegram.
- `docs/ARCHITECTURE.md` — *This document*: deep-dive explanation of what every piece does and why it was built this way.
- `docs/SETUP.md` — Builder setup checklist (OCI, S3 bucket, Tailscale org/ACLs/OAuth, OpenRouter, GitHub Secrets/Variables).
- `docs/DEV-ENVIRONMENT.md` — Linux workstation setup with Google Antigravity (`agy` / App / IDE) and GitHub CLI (`gh`) over HTTPS.
- `docs/OPERATOR-GUIDE.md` — Plain-English day-to-day usage guide for Hermes, n8n, Telegram, model switching, and upgrades.
- `docs/EXPERIMENTS.md` — Fun copy-paste prompts, home/DIY experiments, and the 5-level AI Lab quest list.
- `docs/MAINTENANCE.md` — Tech-support runbook (safe boot-disk rebuilds, key rotation, Tailscale SSH commands, backup restores, OCI capacity retries).
