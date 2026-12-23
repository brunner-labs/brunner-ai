# AI Lab Operator Guide

Welcome to your private cloud AI Lab! Everything runs on your own private network (**Tailscale**) so nobody on the public internet can see or reach it, and all your workflows, chats, memories, and skills are saved safely on a dedicated **75 GB persistent storage disk**.

---

## 1. Getting Connected (One-Time Setup on Your Computer or Phone)

1. Download and install **Tailscale** from [tailscale.com/download](https://tailscale.com/download).
2. Click **Sign in**, choose **Sign in with GitHub**, and sign in with your GitHub account.
3. Make sure the Tailscale toggle in your menu bar / system tray is **Connected**.

Once Tailscale is connected, you can open your AI Lab from any browser on that device.

---

## 2. Opening Your Apps

Replace `<lab-address>` below with the private `.ts.net` address listed for the lab machine in your Tailscale menu (for example, `ai-lab.tail12345.ts.net`):

| App | Private URL | What It Does |
| --- | --- | --- |
| **Hermes Agent Web UI** | `https://<lab-address>` | Chat with Hermes, inspect memories & skills, view analytics and tasks |
| **n8n Automations** | `https://<lab-address>:8443` | Build visual workflows and connect Hermes to schedules, emails, APIs, and tools |

> **Tip:** Bookmark both URLs in your browser! They only work while Tailscale is turned on.
>
> **Shared Workspace (`/workspace`):** Both Hermes Agent and n8n share a persistent `/workspace` folder (`/mnt/data/workspace` on the cloud VM, with `/workspace/inbox` and `/workspace/notes` subfolders) so workflows and chats can easily share files, notes, and saved briefings.

---

## 3. Starter Pack: Ready-to-Import n8n Workflows & Hermes Skills

Your AI Lab ships with **7 ready-to-import n8n workflows** (in `app/n8n-workflows/`, and copied into `~/ai-lab/starter-workflows/` if using the USB kit) and **3 built-in Hermes skills** (automatically loaded into Hermes). See **[Lab Experiments & Prompt Playbook](EXPERIMENTS.md)** for fun ideas to try!

### Starter n8n Workflows
| File | What It Does | Credential Needed |
| --- | --- | --- |
| `hermes-agent-starter.json` | Simple test prompt sent directly to Hermes Agent | Hermes (`Authorization: Bearer <HERMES_API_KEY>`) |
| `model-arena.json` | Web form that compares **two OpenRouter models side by side** on the same prompt | OpenRouter (`Authorization: Bearer <OPENROUTER_API_KEY>`) |
| `three-persona-roundtable.json` | Web form that answers one question from **3 contrasting personas** (Teacher, Skeptical Engineer, Brainstormer) | OpenRouter |
| `photo-identifier.json` | Web form with **photo upload** ("What is this?") powered by a vision-capable OpenRouter model | OpenRouter |
| `url-article-summarizer.json` | Web form where you paste any article URL and Hermes returns a 5-bullet summary | Hermes |
| `morning-briefing.json` | Scheduled RSS news digest summarized by Hermes using the `daily-briefing` skill | Hermes |
| `openrouter-credit-watchdog.json` | Checks your OpenRouter spend & remaining credit balance (with `< $2` alert branch) | OpenRouter |

**How to import any workflow:**
1. Open **n8n** (`https://<lab-address>:8443`).
2. Click **Create Workflow → ⋮ (top right) → Import from File** and pick a JSON file from `app/n8n-workflows/`.
3. Follow the sticky note inside the workflow to attach your **Header Auth** credential once (n8n saves it for all future workflows!).
4. Click **Test workflow**!

Because Hermes exposes an OpenAI-compatible API at `http://hermes-agent:8642/v1` inside the lab, you can reuse that same URL and credential in any n8n HTTP Request or OpenAI-compatible AI node.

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
   - `anthropic/claude-sonnet-4.5` — strong all-around reasoning & tool use (uses credits)
   - `openrouter/auto` — OpenRouter's automatic paid frontier router (picks a strong active model automatically; never goes stale)
   - `openai/gpt-4o-mini` — fast, low-cost everyday helper (uses credits)
   - `nousresearch/hermes-4-70b` — Nous Research's open-weights Hermes model (uses credits)
   - `openrouter/auto` — lets OpenRouter pick automatically across paid models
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
   - **`backup`** — creates a fresh backup snapshot right now (keeps the 7 most recent backups).
   - **`status`** — checks free disk space on the 75 GB volume and confirms all apps are running.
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
