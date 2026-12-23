# Maintenance & Tech Support Runbook

This runbook covers day-2 operations, key rotation, safe OS/boot-volume upgrades that preserve the **75 GB persistent volume**, and backup restoration.

---

## 1. How the Two Disks Work

| Disk | Size | Mount | Purpose | Survives OS Rebuild? |
| --- | --- | --- | --- | --- |
| Boot Volume | 50 GB | `/` | Ubuntu 24.04 ARM64, Docker Engine, Tailscale, 2 GB swapfile | Replaced on OS rebuild |
| Persistent Volume (`oci_core_volume.data`) | 75 GB | `/mnt/data` | Hermes memories/skills/sessions/config, n8n DB/workflows/credentials, Tailscale node state, backups | **Yes (`prevent_destroy = true`)** |

On every boot, `/usr/local/bin/ai-lab-bootstrap.sh` checks `blkid` on `/dev/oracleoci/oraclevdb`. If an `ext4` filesystem already exists, it **never formats the volume**—it simply mounts it at `/mnt/data` and starts Docker Compose against the existing data.

---

## 2. Routine Tasks (No SSH Needed — Via GitHub Actions)

All common operations live under **Actions → Lab Maintain & Upgrade**:

- **Rotate or add `OPENROUTER_API_KEY`**:
  1. Update `OPENROUTER_API_KEY` in **Settings → Secrets and variables → Actions → Secrets**.
  2. Run **Lab Maintain & Upgrade** with `action: sync-config`.
  3. Zero VM downtime or rebuild—containers recreate with the updated `.env` in ~20 seconds.
- **Upgrade Hermes Agent & n8n containers**:
  1. Run **Lab Maintain & Upgrade** with `action: upgrade` (or `sync-config-and-upgrade` if you also updated `app/docker-compose.yml` or scripts in git).
  2. Automatically creates a timestamped snapshot in `/mnt/data/backups/` before pulling new ARM64 images and restarting containers.
- **Refresh / reset the 7 starter n8n workflows & re-publish forms**:
  1. Run **Lab Maintain & Upgrade** with `action: refresh-workflows` (`ai-lab-maintain.sh seed-n8n --force-workflows`).
  2. Updates the 7 starter workflows in place by ID, re-publishes the 4 on-demand forms, and restarts n8n without touching any custom workflows you created.
- **Pin or roll back a broken container version**:
  1. Set `HERMES_IMAGE_TAG` or `N8N_IMAGE_TAG` in GitHub Repository Variables to a known-good version tag.
  2. Run **Lab Maintain & Upgrade** with `action: sync-config-and-upgrade`.

---

## 3. Upgrading or Rebuilding the 50 GB Boot Volume (Preserving 75 GB Data)

When you want a fresh Ubuntu boot image (e.g., clean OS upgrade or recovery from a broken host package) without touching the 75 GB persistent volume:

1. Run **Actions → Lab Maintain & Upgrade** with `action: backup` first for extra safety.
2. Run **Actions → Infra Apply → Run workflow** and check **`replace_instance: true`**.
3. OpenTofu executes `tofu apply -replace=oci_core_instance.lab`:
   - Detaches the 75 GB volume cleanly from the old VM.
   - Replaces the 50 GB boot volume + VM with the latest Canonical Ubuntu 24.04 ARM64 image.
   - Re-attaches the exact same 75 GB `oci_core_volume.data` (`prevent_destroy = true`).
   - Boots, detects the existing `ext4` filesystem, mounts `/mnt/data`, restores the saved Tailscale node identity from `/mnt/data/tailscale` (same machine ID, Tailscale IP, and hostname—no `-1` duplicate node!), restores Tailscale Serve HTTPS routes, and starts Hermes + n8n with all prior workflows and memories intact.
4. *(Note)* You only need to manually remove the old machine in **Tailscale Admin Console → Machines** if you **also** terminate/wipe the 75 GB persistent volume (which clears `/mnt/data/tailscale`).

---

## 4. Direct Tech Support Over Tailscale SSH

Because Tailscale SSH is enabled for `autogroup:admin`, you can SSH straight into the VM from any admin device on the tailnet (no public port 22, no SSH key files):

```bash
ssh ubuntu@<your-ts-hostname>
```

Useful commands on the host:

```bash
# Show private HTTPS URLs
sudo /usr/local/bin/ai-lab-maintain.sh show-urls

# Full status including disk usage, containers, backups, and Tailscale Serve routes
sudo /usr/local/bin/ai-lab-maintain.sh status

# Check bootstrap / boot logs
journalctl -u ai-lab -n 100 --no-pager

# Tail container logs
docker compose -f /mnt/data/config/docker-compose.yml --env-file /mnt/data/config/.env logs -f --tail=100

# Run Hermes CLI directly against the persistent /mnt/data/hermes state
docker exec -it hermes-agent hermes model

# Reset n8n owner password if ever forgotten (re-enables browser owner setup / seed-n8n)
docker exec -u node n8n n8n user-management:reset && docker restart n8n
```

---

## 5. Automated Backups & Restoring from `/mnt/data/backups`

Backups are stored at `/mnt/data/backups/ai-lab-backup-YYYYMMDDTHHMMSSZ.tar.gz`:
- **Automatic schedule:** A local systemd timer (`ai-lab-backup.timer`, enabled automatically by bootstrap and `sync-config`) creates a backup every **Sunday at 03:00 UTC** (with `Persistent=true` so missed runs catch up after a reboot). Backups also run automatically before every `upgrade`.
- **SQLite-safe live snapshots:** `ai-lab-maintain.sh backup` uses Python's `sqlite3` online backup API to snapshot live `n8n` and `hermes` SQLite databases cleanly without stopping the containers or capturing mid-transaction WAL files.
- **Automatic cleanup:** Only the **7 most recent** snapshots are retained automatically (`BACKUP_KEEP_COUNT`, default `7`), keeping ~7 weeks of rolling history without risking the 75 GB disk budget.

To restore a backup:

```bash
ssh ubuntu@<your-ts-hostname>

# 1. Stop containers so SQLite / state files aren't being written
sudo docker compose -f /mnt/data/config/docker-compose.yml --env-file /mnt/data/config/.env down

# 2. Inspect available backups
sudo ls -lh /mnt/data/backups/

# 3. Restore chosen archive (example)
sudo tar -xzf /mnt/data/backups/ai-lab-backup-YYYYMMDDTHHMMSSZ.tar.gz -C /mnt/data
sudo chown -R 1000:1000 /mnt/data/hermes /mnt/data/n8n /mnt/data/workspace

# 4. Start containers back up
sudo docker compose -f /mnt/data/config/docker-compose.yml --env-file /mnt/data/config/.env up -d
```

---

## 6. Common Troubleshooting

### OCI `Out of host capacity` on Ampere A1 (`VM.Standard.A1.Flex`)
OCI Always Free ARM capacity varies by Availability Domain:
1. Change `AVAILABILITY_DOMAIN_INDEX` in GitHub Repository Variables from `0` to `1` (or `2`).
2. Re-run **Actions → Infra Apply**.
*(Note: Once the 75 GB persistent volume is created in an Availability Domain, keep `AVAILABILITY_DOMAIN_INDEX` matched to that AD so the volume and VM stay in the same AD.)*

### Tailscale Serve returns an HTTPS certificate error
Confirm **MagicDNS** and **HTTPS Certificates** are both enabled in **Tailscale Admin Console → DNS**, then run **Actions → Lab Maintain & Upgrade** with `action: repair-serve`.

### Hermes Webapp login or Host header issues
- Run **Actions → Lab Maintain & Upgrade → `sync-config`** so `HERMES_DASHBOARD_PUBLIC_URL` matches the current Tailscale MagicDNS FQDN and `HERMES_DASHBOARD_PASSWORD` is freshly hashed into `/mnt/data/hermes/.env` (without `HERMES_DASHBOARD_SESSION_TOKEN`, which would disable browser sign-in).
- To verify the configured Basic Auth username over Tailscale SSH: `sudo grep HERMES_DASHBOARD_BASIC_AUTH_USERNAME /mnt/data/hermes/.env`.

### Tearing Down Compute While Keeping Data
Running **Actions → Infra Destroy** requires typing `DESTROY-COMPUTE` and destroys only the VM and networking. `oci_core_volume.data` has `prevent_destroy = true` in HCL so your 75 GB persistent disk is never deleted accidentally. To permanently wipe the 75 GB volume too, terminate it in **OCI Console → Storage → Block Volumes** (and remove the stale resource from state / re-apply if starting fresh), or temporarily remove `prevent_destroy = true` in `infra/storage.tf`.
