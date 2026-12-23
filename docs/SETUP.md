# Initial Setup Guide (Builder)

Everything runs inside **GitHub Actions**—you do not need OpenTofu installed locally. Because this is a **public repository**, **never commit** OCIDs, regions, namespaces, tailnet names, IPs, or API keys; enter them exclusively as GitHub Secrets and Variables below.

---

## 1. Prerequisites Overview

You will configure four free/pay-as-you-go services:
1. **Oracle Cloud Infrastructure (OCI)** — API key + S3-compatible state bucket (Always Free)
2. **Tailscale** — Tailnet backed by your **GitHub Organization** + OAuth client
3. **OpenRouter** — API key with optional spend limit (can be added later!)
4. **GitHub Repository / Environment** — Secrets, Variables, and collaborator permissions

---

## 2. OCI Setup (Always Free)

### 2.1 Collect OCI API Credentials
1. In the OCI Console, open your **Profile → User Settings → API Keys → Add API Key**.
2. Generate a new key pair, download the private key (`.pem`), and copy the **Configuration File Preview** values:
   - `tenancy` → `OCI_TENANCY_OCID`
   - `user` → `OCI_USER_OCID`
   - `fingerprint` → `OCI_FINGERPRINT`
   - `region` → `OCI_REGION`
   - Contents of the downloaded `.pem` file → `OCI_PRIVATE_KEY`
3. Decide which compartment to deploy into (the root compartment OCID equals `OCI_TENANCY_OCID`, or create a dedicated compartment) → `OCI_COMPARTMENT_OCID`.

### 2.2 Create OCI Object Storage Bucket for OpenTofu State (Free Tier)
OCI Always Free includes 20 GB of Object Storage.
1. Go to **Storage → Buckets → Create Bucket**:
   - Name: pick a private name (e.g. `tofu-state-ai-lab`) → `OCI_STATE_BUCKET`
   - Visibility: **Private**
   - Enable **Object Versioning** (recommended for state recovery)
2. Find your Object Storage **Namespace** under **Governance & Administration → Tenancy Details** → `OCI_NAMESPACE`.
3. Create S3-compatible credentials under **Profile → User Settings → Customer Secret Keys → Generate Secret Key**:
   - Access Key → `OCI_S3_ACCESS_KEY`
   - Secret Key (shown once) → `OCI_S3_SECRET_KEY`

---

## 3. Tailscale Setup (GitHub Organization)

1. Go to [login.tailscale.com](https://login.tailscale.com) and sign in using **GitHub** (select your GitHub Organization so all org members—such as you and the lab operator—share the same tailnet).
2. In the **Tailscale Admin Console → DNS**:
   - Enable **MagicDNS**
   - Enable **HTTPS Certificates** (required for `tailscale serve` automatic TLS)
3. In **Access Controls**, configure `tagOwners`, `grants`, and `ssh` so the cloud VM (`tag:ai-lab`), GitHub Actions (`tag:ci`), your tailnet members, and the optional USB gift bridge (`tag:operator`, see [usb-kit/README.md](../usb-kit/README.md)) can reach the lab cleanly:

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
  ],
  "ssh": [
    {
      "action": "accept",
      "src": ["autogroup:admin", "tag:ci"],
      "dst": ["tag:ai-lab"],
      "users": ["ubuntu", "root"]
    }
  ]
}
```

4. In **Settings → Trust credentials** (direct link: `https://login.tailscale.com/admin/settings/oauth`), click **Credential → OAuth**:
   - Enter a description (e.g., `ai-lab-ci-and-vm`) and click **Continue**
   - Scopes: **Auth Keys → Write**
   - Tags: select both `tag:ai-lab` and `tag:ci` *(you must save the Access Controls ACL in step 3 first so these tags appear in the dropdown)*
   - Click **Generate credential**
   - Save the **Client ID** → `TS_OAUTH_CLIENT_ID`
   - Save the **Client Secret** (`tskey-client-...`) → `TS_OAUTH_SECRET` *(shown only once!)*
   - *Why OAuth?* Unlike standard auth keys, OAuth client secrets do not expire after 90 days—both initial VM enrollment and GitHub Actions maintenance SSH use this single credential.

---

## 4. OpenRouter Setup (Can Be Done Before or After Deploy)

1. Create an account at [openrouter.ai](https://openrouter.ai) and add credits.
2. Go to **Keys → Create Key**, optionally set a monthly **Credit Limit** (recommended so runaway workflows can't drain your balance), and copy the `sk-or-v1-...` key → `OPENROUTER_API_KEY`.
3. *Tip:* You can leave `OPENROUTER_API_KEY` empty during your initial infrastructure deployment and add it later—just run **Actions → Lab Maintain & Upgrade → `sync-config`** once you add the secret.

---

## 5. Generate Random App & Encryption Secrets

Run these locally (never commit the outputs) or use a password manager to generate 32-byte hex secrets:

```bash
openssl rand -hex 32   # -> TOFU_STATE_ENCRYPTION_PASSPHRASE (save in your password manager!)
openssl rand -hex 32   # -> N8N_ENCRYPTION_KEY (save in your password manager!)
openssl rand -hex 32   # -> HERMES_API_KEY (share with operator to connect n8n -> Hermes)
# Also pick a memorable browser login password for -> HERMES_DASHBOARD_PASSWORD
```

> **Important:** Back up `TOFU_STATE_ENCRYPTION_PASSPHRASE` and `N8N_ENCRYPTION_KEY` in a password manager. Losing the OpenTofu passphrase locks the encrypted state file; losing the n8n encryption key prevents n8n from decrypting saved workflow credentials.

---

## 6. Configure GitHub Environment, Secrets & Variables

1. In your GitHub repo, go to **Settings → Environments → New environment** and name it `production`.
   - *(Optional)* Enable **Required reviewers** and add yourself (and/or the operator) so `Infra Apply` and `Infra Destroy` pause for a 1-click approval.
2. Under **Settings → Collaborators and teams**, grant the operator **Admin** (or **Maintain** + Environment secret access) if you want them to be able to update/trigger workflows and manage shared project secrets. Note that GitHub Secrets are write-only once saved, so share `HERMES_API_KEY` (for wiring n8n) and `HERMES_DASHBOARD_PASSWORD` (for Hermes Web UI login) via a password manager or secure note.

### Required GitHub Secrets (`Settings → Secrets and variables → Actions → Secrets`)

Store all of the following as **Secrets** (not Variables) so GitHub automatically masks them in public workflow logs:

| Secret Name | Required | Description |
| --- | --- | --- |
| `OCI_TENANCY_OCID` | Yes | OCI Tenancy OCID |
| `OCI_USER_OCID` | Yes | OCI API User OCID |
| `OCI_COMPARTMENT_OCID` | Yes | Target OCI Compartment OCID |
| `OCI_FINGERPRINT` | Yes | OCI API Key Fingerprint |
| `OCI_PRIVATE_KEY` | Yes | Full PEM contents of OCI API private key |
| `OCI_REGION` | Yes | OCI region (e.g., `us-ashburn-1`) |
| `OCI_NAMESPACE` | Yes | OCI Object Storage tenancy namespace |
| `OCI_STATE_BUCKET` | Yes | OCI Object Storage bucket name for OpenTofu state |
| `OCI_S3_ACCESS_KEY` | Yes | OCI Customer Secret Key Access Key |
| `OCI_S3_SECRET_KEY` | Yes | OCI Customer Secret Key Secret Key |
| `TOFU_STATE_ENCRYPTION_PASSPHRASE` | Yes | 16+ char passphrase for OpenTofu state encryption |
| `TS_OAUTH_CLIENT_ID` | Yes | Tailscale OAuth Client ID |
| `TS_OAUTH_SECRET` | Yes | Tailscale OAuth Client Secret (`tskey-client-...`) |
| `TS_HOSTNAME` | Yes | Tailscale node name (e.g., `ai-lab`) |
| `N8N_ENCRYPTION_KEY` | Yes | 32-char secret for n8n credential encryption |
| `HERMES_API_KEY` | Yes | 32-char Bearer token for Hermes OpenAI-compatible API |
| `OPENROUTER_API_KEY` | Optional* | OpenRouter API key (`sk-or-...`) — add anytime and run `sync-config` |
| `HERMES_DASHBOARD_PASSWORD` | Recommended | Browser sign-in password for Hermes Web UI (also used for automated n8n owner setup if `N8N_OWNER_PASSWORD` isn't set; use 8+ chars with 1+ uppercase & 1+ number; username defaults to `admin@ailab.local`) |
| `N8N_OWNER_EMAIL` | Optional | Override the default `admin@ailab.local` login email for automated first-boot n8n owner setup (and shared Hermes fallback) |
| `N8N_OWNER_PASSWORD` | Optional | Override `HERMES_DASHBOARD_PASSWORD` if you want a separate n8n owner password (requires 8+ chars, 1+ uppercase letter, 1+ number) |
| `TELEGRAM_BOT_TOKEN` | Optional | Bot token from `@BotFather` to message Hermes from Telegram (outbound polling; no public ports) |
| `TELEGRAM_ALLOWED_USERS` | Optional | Comma-separated numeric Telegram user IDs (from `@userinfobot`) allowed to message the bot |
| `OCI_BUDGET_ALERT_EMAIL` | Recommended | Email address(es) (comma-separated) for OCI \$1 actual & forecast monthly spend alerts |
| `SSH_PUBLIC_KEY` | Optional | Break-glass SSH public key (Tailscale SSH works without this) |

### GitHub Variables (`Settings → Secrets and variables → Actions → Variables`)

Non-identifying knobs that the operator can adjust anytime:

| Variable Name | Default | Description |
| --- | --- | --- |
| `OPENROUTER_MODEL` | `openrouter/free` | Default OpenRouter model slug for Hermes Agent (free tool-calling router; switch to any paid model anytime) |
| `HERMES_DASHBOARD_USERNAME` | `admin@ailab.local` | Shared browser sign-in username for Hermes Web UI and n8n (override via Secret if using a real email) |
| `N8N_OWNER_FIRST_NAME` | `Lab` | First name for optional automated n8n owner setup |
| `N8N_OWNER_LAST_NAME` | `Owner` | Last name for optional automated n8n owner setup |
| `LAB_TIMEZONE` | `UTC` | IANA timezone for n8n schedules (e.g., `America/Chicago`) |
| `AVAILABILITY_DOMAIN_INDEX` | `0` | OCI Availability Domain index (`0`, `1`, or `2` if an AD is out of A1 capacity) |
| `HERMES_IMAGE_TAG` | `latest` | Docker image tag for `nousresearch/hermes-agent` |
| `N8N_IMAGE_TAG` | `latest` | Docker image tag for `docker.n8n.io/n8nio/n8n` |
| `PROJECT_NAME` | `ai-lab` | Generic OCI resource name prefix |

---

## 7. Deploy the Lab

1. Open **Actions → Infra Plan & Validate → Run workflow** to confirm everything validates and plans cleanly.
2. Open **Actions → Infra Apply → Run workflow** (leave `replace_instance` unchecked).
   - *If OCI reports `Out of host capacity`*: change `AVAILABILITY_DOMAIN_INDEX` to `1` (or `2`) in GitHub Variables and re-run `Infra Apply`.
3. Wait **3–5 minutes** after `Infra Apply` succeeds for cloud-init to finish installing Docker, mounting `/mnt/data`, joining Tailscale, and pulling the ARM64 containers.
4. Verify in **Tailscale Admin Console → Machines** that your new node appears as connected (tagged `tag:ai-lab`).
5. Run **Actions → Lab Maintain & Upgrade → Run workflow** with `action: status` to confirm `/mnt/data` (75 GB), both containers (`hermes-agent` and `n8n`), and all three Tailscale Serve HTTPS routes (`:443` Webapp, `:8443` n8n, `:8642` API) are healthy.

---

## 8. First-Time App Wiring (Automated!)

1. From any device connected to your Tailscale tailnet, open:
   - **Hermes Web UI:** `https://<your-ts-hostname>.<your-tailnet>.ts.net`
   - **n8n:** `https://<your-ts-hostname>.<your-tailnet>.ts.net:8443`
2. **Automatic n8n setup & seeding:**
   - If you configured `HERMES_DASHBOARD_PASSWORD` (8+ chars, 1+ uppercase, 1+ number) or `N8N_OWNER_PASSWORD`, first boot (or **Actions → Lab Maintain & Upgrade → `sync-config`**) automatically creates your `admin@ailab.local` n8n owner account, seeds your **`Hermes Agent API`**, **`OpenRouter`**, and **`OpenRouter Account`** credentials, imports all **7 pre-wired starter workflows**, and pre-publishes the 4 interactive AI forms (`/form/model-arena`, `/form/roundtable`, `/form/photo-id`, `/form/summarizer`) with `Show Answer` completion screens.
   - If you left `N8N_OWNER_EMAIL` / `N8N_OWNER_PASSWORD` blank, simply finish n8n's browser owner-setup screen once, then run **Actions → Lab Maintain & Upgrade → `sync-config`** to auto-seed all credentials and starter workflows.
   - Rotating `OPENROUTER_API_KEY` or `HERMES_API_KEY` later and running `sync-config` automatically updates both Hermes and n8n credentials in place (without overwriting edited workflows).
