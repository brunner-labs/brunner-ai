# Linux Development Environment Setup (Antigravity + GitHub CLI)

This guide explains how to set up a **Linux** workstation to develop and contribute to this repository using **Google Antigravity** and the **GitHub CLI (`gh`)** over **HTTPS**—from installing prerequisites to cloning, branching, and opening Pull Requests (Merge Requests / MRs).

---

## 1. Prerequisites (Git, `curl`, `jq`, Docker)

Install the base command-line tools for your Linux distribution:

### Debian / Ubuntu
```bash
sudo apt update
sudo apt install -y git curl jq ca-certificates gnupg
```

### Fedora / RHEL
```bash
sudo dnf install -y git curl jq ca-certificates
```

### Arch Linux
```bash
sudo pacman -S --needed git curl jq ca-certificates
```

*(Optional)* If you plan to test the local All-in-Docker stack (`local/`), install Docker Engine and the Compose plugin:
```bash
curl -fsSL https://get.docker.com | sh
sudo usermod -aG docker "$USER"
# Log out and back in so the docker group membership takes effect
```

---

## 2. Install GitHub CLI (`gh`) & Configure HTTPS Git Auth

Using `gh` handles HTTPS authentication with GitHub automatically via browser OAuth—no SSH keys or manual Personal Access Tokens required.

### 2.1 Install `gh`

**Debian / Ubuntu** (official GitHub CLI repository for the latest release):
```bash
sudo mkdir -p -m 755 /etc/apt/keyrings
curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
  | sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg >/dev/null
sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
  | sudo tee /etc/apt/sources.list.d/github-cli.list >/dev/null
sudo apt update
sudo apt install -y gh
```

**Fedora / RHEL:**
```bash
sudo dnf install -y gh
```

**Arch Linux:**
```bash
sudo pacman -S --needed github-cli
```

Verify installation:
```bash
gh --version
```

### 2.2 Authenticate `gh` over HTTPS
Run the interactive login wizard:
```bash
gh auth login
```
Select the following options when prompted:
1. **Where do you use GitHub?** → `GitHub.com`
2. **Preferred protocol for Git operations?** → `HTTPS`
3. **Authenticate Git with your GitHub credentials?** → `Yes`
4. **How would you like to authenticate?** → `Login with a web browser` (follow the one-time code prompt in your browser)

Ensure Git's credential helper is wired to `gh` for all HTTPS operations, then verify:
```bash
gh auth setup-git
gh auth status
```

### 2.3 Configure Your Git Commit Identity (Public-Repo Safe)
Because this is a **public repository**, use your GitHub privacy-preserving `users.noreply.github.com` email (found under **GitHub → Settings → Emails**) rather than a personal email or local hostname:

```bash
git config --global user.name "Your Name"
git config --global user.email "<id>+<username>@users.noreply.github.com"
git config --global init.defaultBranch main
```

---

## 3. Install Google Antigravity on Linux

Google Antigravity provides both a **CLI (`agy`)** and the **desktop Antigravity App / IDE** (plus official extensions for VS Code, JetBrains, Zed, and others). You can install either or both depending on how you prefer to work.

### Option A: Antigravity CLI (`agy`) — Works on Desktop & Headless/SSH Linux
1. Run the official Linux installer (installs into your user directory; no `sudo` needed):
   ```bash
   curl -fsSL https://antigravity.google/cli/install.sh | bash
   ```
2. Reload your shell (or open a new terminal) and verify:
   ```bash
   agy --version
   ```
3. On first launch (`agy`), follow the sign-in prompt (**Continue with Google**). On a Linux desktop this opens your browser automatically; over SSH it prints a login URL you can open locally.

### Option B: Antigravity Desktop App / IDE (Linux GUI)
1. Download the official Linux archive (`.tar.gz`, x64 or ARM64) from [antigravity.google/download](https://antigravity.google/download).
2. Extract the archive to a local directory (for example, `~/.local/opt/antigravity`) and launch the application, or install the official Antigravity extension inside your existing editor (VS Code, JetBrains, Zed, etc.—see [antigravity.google/docs/ide/extensions](https://antigravity.google/docs/ide/extensions)).
3. Sign in with your Google account and open the cloned repository folder as a project/workspace.

---

## 4. Clone the Repository (HTTPS via `gh`)

Replace `<org>/<repo>` with the GitHub organization and repository name:

```bash
mkdir -p ~/git
cd ~/git
gh repo clone <org>/<repo>
cd <repo>
```

Verify the remote is using HTTPS and you are on `main`:
```bash
git remote -v
git status
```

---

## 5. Open the Repository in Antigravity

- **Antigravity App / IDE:** Open **Projects → Open Folder** and select `~/git/<repo>`.
- **Antigravity CLI (`agy`):** Launch directly from the repository root:
  ```bash
  cd ~/git/<repo>
  agy
  ```

### Public-Repo Hygiene Rules While Developing
- **Never commit** `.env`, `local/data/`, OCIDs, IP addresses, Tailscale hostnames, API keys, or private keys (`.gitignore` blocks common secret files, but always inspect `git status` and `git diff` before committing).
- Store all cloud/app secrets strictly in **GitHub Actions Secrets** (see [docs/SETUP.md](SETUP.md)).

---

## 6. Daily Git Workflow: Branches & Pull Requests (MRs)

> **Note:** GitHub calls Merge Requests (MRs) **Pull Requests (PRs)**. The workflow below uses `gh pr` to create, check, and merge them from the terminal.

### 6.1 Start a New Feature / Phase Branch
Always branch from an up-to-date `main`:
```bash
git checkout main
git pull
git checkout -b phase-1        # or e.g. feat/proxmox-variant, fix/backup-retention
```

*(Git branch names cannot contain spaces—use hyphens like `phase-1` or `feat/my-change`.)*

### 6.2 Review, Stage & Commit Changes
```bash
git status
git diff
git add <file-or-directory>
git commit -m "Describe what changed and why"
```

### 6.3 Push Your Branch Over HTTPS
The first time you push a new branch, set its upstream tracking branch with `-u`:
```bash
git push -u origin HEAD
```
Subsequent pushes on the same branch only need:
```bash
git push
```

### 6.4 Create a Pull Request (MR) with `gh`
Interactive mode (prompts for title, description, reviewers, and draft status):
```bash
gh pr create
```

Or non-interactively in one command:
```bash
gh pr create \
  --base main \
  --title "Phase 1: Add Linux Antigravity dev environment guide" \
  --body "Adds docs/DEV-ENVIRONMENT.md covering Linux setup, gh HTTPS auth, branching, and PR workflow."
```

Useful flags:
- `--draft` — open as a Draft PR/MR while work is still in progress
- `--fill` — pre-fill title and body from your commit messages
- `--web` — open the PR creation form directly in your browser

### 6.5 Check CI Status, Review & Merge
Every PR touching `infra/`, `app/`, `local/`, or `usb-kit/` automatically runs **Infra Plan & Validate** (OpenTofu formatting/validation, shell syntax checks, JSON validation, and cloud-init size check):

```bash
# View PR status and live GitHub Actions check results
gh pr status
gh pr checks --watch

# Open the PR in your browser to review diffs or leave comments
gh pr view --web

# Once checks pass and review is approved, merge and delete the remote branch
gh pr merge --squash --delete-branch
```

### 6.6 Clean Up Locally After Merging
```bash
git checkout main
git pull
git branch -d phase-1
```

---

## 7. Quick Reference Cheat Sheet

| Task | Command |
| --- | --- |
| Authenticate GitHub over HTTPS | `gh auth login` then `gh auth setup-git` |
| Clone repository over HTTPS | `gh repo clone <org>/<repo>` |
| Launch Antigravity CLI in repo | `agy` |
| Create & switch to a new branch | `git checkout -b <branch-name>` |
| Push branch to GitHub | `git push -u origin HEAD` |
| Open a Pull Request (MR) | `gh pr create --base main` |
| Watch CI checks on current PR | `gh pr checks --watch` |
| Merge PR & clean up branch | `gh pr merge --squash --delete-branch` |
