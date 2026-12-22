# Cloud AI Lab (OCI Always Free + OpenTofu + Tailscale)

Self-hosted private AI lab running **Hermes Agent** (with Web UI & OpenAI-compatible API), **OpenRouter**, and **n8n** on **Oracle Cloud Infrastructure (OCI) Always Free ARM**, provisioned entirely through **GitHub Actions** and **OpenTofu** with zero secrets or identifiable details committed to git.

## Architecture

```mermaid
flowchart LR
  User["Tailnet Devices (Browser / SSH)"] -->|WireGuard + Tailscale HTTPS| TS["Tailscale + Tailscale Serve"]
  GHA["GitHub Actions (OpenTofu + Maintenance)"] -->|OCI API + Encrypted S3 State| OCI["OCI Always Free VCN + VM"]
  GHA -->|Ephemeral Tailscale SSH| TS

  subgraph OCI["OCI VM.Standard.A1.Flex (1 OCPU, 6 GB RAM, Ubuntu 24.04 ARM64)"]
    TS -->|":443 -> 127.0.0.1:9120"| Hermes["Hermes Agent (Webapp + API + Gateway)"]
    TS -->|":8443 -> 127.0.0.1:5678"| N8N["n8n Workflows"]
    TS -->|":8642 -> 127.0.0.1:8642"| Hermes
    N8N -->|"http://hermes-agent:8642/v1"| Hermes
    Hermes -->|HTTPS| OR["OpenRouter API"]
    Hermes --> Vol["75 GB Persistent Volume (/mnt/data)"]
    N8N --> Vol
  end
```

## Highlights

- **OCI Always Free budget friendly**: 1 Ampere A1 OCPU, 6 GB RAM, 50 GB boot volume, and 75 GB persistent block volume (coexists alongside an existing 1 OCPU / 6 GB / 75 GB Always Free instance right within the 2 OCPU / 12 GB / 200 GB free limits).
- **Zero public application exposure**: New isolated VCN with zero open TCP ports; all access (Hermes Web UI, n8n, API, and SSH) runs exclusively over your private **Tailscale** tailnet with automatic TLS via `tailscale serve` (no Funnel).
- **Persistent 75 GB data disk (`prevent_destroy = true`)**: All Hermes memories, skills, sessions, config, n8n workflows/credentials, and local backups live on `/mnt/data`. Rebuilding or upgrading the 50 GB OS boot disk preserves all data automatically.
- **Public-repo safe**: All OCIDs, regions, namespaces, keys, and tailnet hostnames live exclusively in GitHub Actions Secrets; OpenTofu uses native client-side AES-GCM state encryption in OCI Object Storage (S3-compatible API).
- **One-click maintenance in GitHub Actions**: Sync rotated OpenRouter keys, switch default models, back up `/mnt/data`, and upgrade Hermes/n8n containers without needing local OpenTofu or SSH setups.

## Documentation

- **[User Guide (What You Can Do)](docs/USER-GUIDE.md)** — Plain-English guide to everything you can do with Hermes Agent, OpenRouter, n8n, `/workspace`, and Telegram.
- **[Architecture & Design Guide](docs/ARCHITECTURE.md)** — Deep-dive learning guide explaining what every component does and why it was built this way.
- **[Gift Landing Page (QR Code Ready)](site/index.html)** — Mobile- and desktop-friendly overview page deployable via GitHub Pages for printing as a QR code on a gift card.
- **[Printable 1-Page Welcome Card](docs/WELCOME-CARD.md)** — Gift-ready 1-page quick-start card with fill-in-the-blank URLs and 5 first-day experiments.
- **[Lab Experiments & Prompt Playbook](docs/EXPERIMENTS.md)** — Non-technical menu of fun prompts, home/DIY experiments, and the 5-level AI Lab quest list.
- **[Linux Dev Environment Guide](docs/DEV-ENVIRONMENT.md)** — Set up Google Antigravity and GitHub CLI (`gh`) over HTTPS on Linux to clone, branch, and open Pull Requests (MRs).
- **[Setup Guide (OCI Cloud)](docs/SETUP.md)** — Initial OCI, S3 state bucket, Tailscale (GitHub org), OpenRouter, and GitHub Actions Secrets/Variables setup.
- **[Local All-in-Docker Guide](local/README.md)** — Run the full Hermes + n8n + OpenRouter stack locally in Docker (with an optional Tailscale sidecar profile).
- **[USB Gift Kit (Docker Bridge)](usb-kit/README.md)** — Deliver the running cloud lab on a thumbdrive using a non-invasive Docker Tailscale + Caddy `localhost` bridge (openSUSE-ready, plus Day 2 local-porting instructions).
- **[Operator Guide](docs/OPERATOR-GUIDE.md)** — Day-to-day plain-English guide for opening Hermes & n8n, connecting workflows, changing models, and running upgrades.
- **[Maintenance & Support Runbook](docs/MAINTENANCE.md)** — Upgrading the 50 GB OS boot disk while preserving the 75 GB data volume, rotating keys, restoring backups, and troubleshooting.

## Repository Layout

| Path | Purpose |
| --- | --- |
| `infra/` | OpenTofu OCI VCN, Always Free ARM VM, 75 GB persistent volume, encrypted S3 backend, and cloud-init template |
| `app/docker-compose.yml` | ARM64 Docker Compose stack for `hermes-agent` (Gateway Webapp + API) and `n8n` |
| `app/scripts/` | Idempotent boot mount/Tailscale bootstrap, config renderer, and maintenance CLI |
| `app/n8n-workflows/` | Starter n8n workflow pre-wired to Hermes Agent's local OpenAI-compatible API |
| `local/` | All-in-Docker local variant (`docker-compose.yml`, `init.sh`, `.env.example`, optional Tailscale sidecar) |
| `usb-kit/` | Thumbdrive delivery kit (`unwrap.sh`, `prepare-usb.sh`, 2-container Tailscale + Caddy `localhost` bridge, and Day 2 local guide) |
| `site/` | Responsive mobile/desktop Gift Landing Page (`index.html`), publishable to GitHub Pages for a printed QR code |
| `.github/workflows/` | `infra-plan.yml`, `infra-apply.yml`, `infra-destroy.yml`, `lab-maintain.yml`, and `deploy-pages.yml` |
