# AI Lab Operator Guide

Welcome to your private cloud AI Lab! Everything runs on your own private network (**Tailscale**) so nobody on the public internet can see or reach it, and all your workflows, chats, memories, and skills are saved safely on a dedicated **75 GB persistent storage disk**.

---

## 1. Getting Connected (Two Ways)

### Option A: USB Gift Bridge (Easiest on Linux — No Host VPN)
If you ran `bash unwrap.sh` from the gift thumbdrive, everything runs inside isolated Docker containers on your computer with zero changes to your system VPN or firewall. Just open **`http://localhost`** (or `http://localhost:8080` if port 80 was busy). See `~/ai-lab/FAQ.md` anytime for start/stop commands.

### Option B: Direct Tailscale App (Any Computer or Phone)
1. Download and install **Tailscale** from [tailscale.com/download](https://tailscale.com/download).
2. Click **Sign in**, choose **Sign in with GitHub**, and sign in with your GitHub account.
3. Make sure the Tailscale toggle in your menu bar / system tray is **Connected**.

---

## 2. Opening Your Apps

Both **Hermes Agent** and **n8n** share the same login username (`admin@ailab.local` by default) and password (also shown on your private `http://localhost` Launchpad sign-in card if stamped onto the USB):

| App | USB Bridge (`localhost`) | Direct Tailscale App | What It Does |
| --- | --- | --- | --- |
| **Launchpad (Home)** | `http://localhost` | — | Live status dots, sign-in card, 1-click AI forms, and quest list |
| **Hermes Agent Web UI** | `http://localhost:9119` | `https://<lab-address>` | Chat with Hermes, inspect memories & skills, and run tasks |
| **n8n Automations** | `http://localhost:5678` | `https://<lab-address>:8443` | Run or customize visual workflows, schedules, and interactive AI forms |

> **Tip:** Bookmark your URLs! Direct `.ts.net` links only work while Tailscale is turned on; `localhost` links work whenever your local Docker bridge is running (`cd ~/ai-lab && docker compose up -d`).
>
> **Shared Workspace (`/workspace`):** Both Hermes Agent and n8n share a persistent `/workspace` folder (`/mnt/data/workspace` on the cloud VM, with `/workspace/inbox` and `/workspace/notes` subfolders) so workflows and chats can easily share files, notes, and saved briefings.

---

## 3. Pre-Loaded Starter Pack: n8n Workflows & Hermes Skills

Your AI Lab comes **pre-loaded and pre-wired** with **7 starter n8n workflows** (already connected to your `Hermes Agent API` and `OpenRouter` credentials — no manual import needed!) and **3 built-in Hermes skills**. The 4 interactive form workflows are **already published** and display their answers right on the page when you hit **Submit**. See **[Lab Experiments & Prompt Playbook](EXPERIMENTS.md)** for fun ideas to try!

### Starter n8n Workflows (Already Loaded in n8n)
| Workflow | Live Form / Trigger | What It Does |
| --- | --- | --- |
| **AI Model Arena** (`model-arena.json`) | `/form/model-arena` *(pre-published)* | Compares **two OpenRouter models side by side** on one prompt (`openrouter/free` vs. `openrouter/auto` by default) |
| **3-Persona Roundtable** (`three-persona-roundtable.json`) | `/form/roundtable` *(pre-published)* | Answers one question from **3 contrasting personas** (Teacher, Skeptical Engineer, Brainstormer) at once |
| **Photo Identifier** (`photo-identifier.json`) | `/form/photo-id` *(pre-published)* | Upload a photo ("What is this?") powered by `openrouter/auto` vision |
| **Web Article Summarizer** (`url-article-summarizer.json`) | `/form/summarizer` *(pre-published)* | Paste any public article URL and Hermes returns a 5-bullet summary |
| **Hermes Agent Starter** (`hermes-agent-starter.json`) | Click **Execute** in n8n | Simple test prompt sent directly to Hermes Agent over `http://hermes-agent:8642/v1` |
| **Daily Morning Briefing** (`morning-briefing.json`) | Click **Execute** or **Publish** | Scheduled RSS news digest summarized by Hermes using the `daily-briefing` skill |
| **OpenRouter Credit Watchdog** (`openrouter-credit-watchdog.json`) | Click **Execute** or **Publish** | Checks your OpenRouter spend & remaining credit balance (with `< $2` alert branch) |

*(Backup copies of all 7 JSON files also live in `~/ai-lab/starter-workflows/` and `app/n8n-workflows/` in GitHub. You can re-sync/reset them anytime via **Actions → Lab Maintain & Upgrade → `refresh-workflows`**.)*

Because Hermes exposes an OpenAI-compatible API at `http://hermes-agent:8642/v1` inside the lab, any new n8n HTTP Request node can reuse the pre-seeded **`Hermes Agent API`** credential, and AI Agent nodes can reuse the pre-seeded **`OpenRouter Account`** credential.

### Starter Hermes Skills (Pre-Loaded Automatically)
Ask Hermes to use these anytime in chat:
- **`ai-lab-tutor`** — Explains AI concepts in plain English with 2-minute hands-on experiments.
- **`n8n-workflow-helper`** — Helps design, troubleshoot, and generate importable n8n workflows tailored to your lab.
- **`daily-briefing`** — Turns news feeds or articles into a calm, scannable daily digest.

---

## 4. Changing the AI Model (OpenRouter)

You can switch which AI model Hermes Agent uses anytime—no terminal required:

1. In GitHub, open this repository and go to **Settings → Secrets and variables → Actions → Variables**.
2. Edit **`OPENROUTER_MODEL`** and set it to any model slug from [openrouter.ai/models](https://openrouter.ai/models). Good everyday options:
   - `openrouter/free` — **default**: OpenRouter's automatic free router (picks an active zero-cost model with tool calling, no credits required)
   - `openrouter/auto` — OpenRouter's automatic paid frontier router (picks a strong active model automatically; never goes stale)
   - Any specific frontier model slug currently listed on [openrouter.ai/models](https://openrouter.ai/models) (Claude, Gemini, GPT, Hermes, Llama, etc.)
3. Go to the **Actions** tab → **Lab Maintain & Upgrade** → **Run workflow**.
4. Choose **`sync-config`** and click the green **Run workflow** button.
5. In about 30 seconds, Hermes will restart using the new model!

---

## 5. Updating Apps & Backing Up Your Data

Whenever you want to pull the newest versions of Hermes Agent and n8n (while automatically creating a backup first):

1. Open the **Actions** tab in GitHub.
2. Click **Lab Maintain & Upgrade** on the left.
3. Click **Run workflow** and choose:
   - **`upgrade`** — backs up all Hermes + n8n data to `/mnt/data/backups`, updates containers to the newest versions, and checks health.
   - **`sync-config`** — syncs updated OpenRouter keys, model changes, and n8n credentials without rebuilding the VM.
   - **`refresh-workflows`** — re-imports the latest 7 starter workflows and re-publishes the 4 interactive forms.
   - **`backup`** — creates a fresh backup snapshot right now (keeps the 7 most recent backups).
   - **`status`** — checks free disk space on the 75 GB volume, persisted Tailscale state, and confirms all apps are running.
   - **`reboot`** — cleanly restarts the server if anything ever feels stuck.

---

## 6. Optional: Message Your AI Lab from Your Phone (Telegram)

Because Hermes connects outbound to Telegram (no public ports needed), you can text your private AI lab from your phone anytime:

1. In Telegram, open a chat with **`@BotFather`**, send `/newbot`, give your bot a name, and copy the bot token.
2. In Telegram, open a chat with **`@userinfobot`** to get your numeric Telegram User ID (this locks the bot so *only* you can message it).
3. Add **`TELEGRAM_BOT_TOKEN`** and **`TELEGRAM_ALLOWED_USERS`** in GitHub **Settings → Secrets and variables → Actions → Secrets**.
4. Run **Actions → Lab Maintain & Upgrade → `sync-config`** — within 30 seconds you can text your bot in Telegram and Hermes will reply using your persistent memories and skills!

---

## 7. Getting Help / Troubleshooting

- **Can't reach the URLs?** Check that **Tailscale** is turned on and signed in on your computer.
- **Hermes says API key missing or out of credits?** Let your OpenRouter sponsor know so they can top up credits or rotate `OPENROUTER_API_KEY` in GitHub Secrets and run `sync-config`.
- **Something broke after an update?** Every upgrade saves a backup first—just ping your tech support contact and they can roll back in minutes using [docs/MAINTENANCE.md](MAINTENANCE.md).
