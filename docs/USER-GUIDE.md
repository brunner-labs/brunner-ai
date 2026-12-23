# AI Lab User Guide: What You Can Do With This Project

Welcome to your private AI Lab! Unlike a regular public chatbot website where your chats vanish, you are locked into a single AI company, and you can't build real automations, this lab gives you **your own private, always-on AI workshop** with **75 GB of dedicated storage** that belongs completely to you.

This guide explains **everything you can actually do with it**—in plain English, no programming required.

---

## 1. What Makes This Different From ChatGPT or Gemini Websites?

| Public Chatbot Website | Your Private AI Lab |
| --- | --- |
| Locked into one company's AI model | **OpenRouter** lets you switch between dozens of free and paid models (Claude, Gemini, GPT, Hermes, Llama, and more) in seconds |
| Forgets your preferences or resets context | **Hermes Agent** keeps persistent long-term memories and notes on your own 75 GB disk |
| Same generic assistant every time | You can teach Hermes **custom reusable Skills** tailored to your hobbies, projects, and style |
| Manual copy-paste only | **n8n** lets you build visual automations—web forms, morning news briefings, photo analyzers, and scheduled jobs that run while you sleep |
| Data lives on a third-party platform | Your memories, workflows, credentials, and files live on **your own encrypted cloud volume** (and can move 100% offline/local anytime) |

---

## 2. What You Can Do With **Hermes Agent** (Your Personal AI Partner)

Open the **Hermes Web UI** (`http://localhost:9119` via the USB bridge, or `https://<lab-address>` via Tailscale) to chat with Hermes and manage its workspace.

### A. Build Long-Term Memory
Hermes remembers facts, preferences, and ongoing projects across sessions.
- **Try saying:** *"Remember that I live in [region], enjoy [hobbies], prefer plain-English explanations, and am currently working on [project]."*
- Later—even weeks later or after a server upgrade—Hermes still knows your context because all memories live on the 75 GB persistent volume (`/mnt/data/hermes`).

### B. Use & Create Reusable Skills
Skills are small instruction manuals (`SKILL.md` files) that teach Hermes *how* to do a specific job well. Your lab comes pre-loaded with three starter skills:
- **`ai-lab-tutor`** — Explains AI concepts with everyday analogies and 2-minute hands-on exercises.
- **`daily-briefing`** — Turns noisy headlines or long articles into calm, scannable digests.
- **`n8n-workflow-helper`** — Designs and debugs visual n8n automations tailored specifically to your lab.

**The coolest part:** You can ask Hermes to **create brand-new skills for itself**!
- *Example:* *"Create a skill called `workshop-planner` that always gives me a tool list, materials estimate, safety checklist, and step-by-step build order whenever I describe a woodworking or home repair project."*

### C. Organize Files & Notes in `/workspace`
Hermes can read and write files inside `/workspace` (`/workspace/inbox` and `/workspace/notes`) on your 75 GB persistent disk:
- Save project plans, checklists, research summaries, or recipes as clean Markdown files.
- Share those exact same files automatically with your **n8n** workflows.

### D. Text Your AI Lab From Your Phone (Optional Telegram Gateway)
Once Telegram is connected (see [Operator Guide](OPERATOR-GUIDE.md#6-optional-message-your-ai-lab-from-your-phone-telegram)), you can text your private bot from anywhere—at the hardware store, on a walk, or while traveling:
- *"Remind me what parts list we saved for the garage project."*
- *"Summarize the pros and cons of these two lawn mower models."*
- Only your numeric Telegram User ID is allowed to message your bot—nobody else can talk to it.

### E. Connect Other Apps to Your Private AI API
Hermes exposes an **OpenAI-compatible API** (`http://localhost:8642/v1` via the USB bridge, or `https://<lab-address>:8642/v1` over Tailscale). Any third-party desktop chat app, coding assistant, or custom script that supports a custom OpenAI Base URL can plug straight into your Hermes Agent and inherit all of its memories and skills.

---

## 3. What You Can Do With **OpenRouter** (One Key, Dozens of AI Models)

Instead of paying \$20/month separately to OpenAI, Anthropic, and Google, your lab connects through **OpenRouter**:

1. **Start at \$0 with `openrouter/free`:** Out of the box, Hermes uses OpenRouter's free router, which automatically picks an active zero-cost model with tool-calling support—perfect for daily experimenting without worrying about spending credits.
2. **Try Frontier Models Pay-As-You-Go:** When credits are added, you only pay pennies (often fractions of a cent per conversation) for the exact tokens you use—so you can use `openrouter/auto` or any active frontier model slug listed on [openrouter.ai/models](https://openrouter.ai/models) on demand.
3. **Compare Models Head-to-Head:** Use the included **AI Model Arena** workflow in n8n to see how a free model compares to a flagship model on the exact same question.
4. **Switch Models With Zero Command-Line Work:** Change `OPENROUTER_MODEL` in GitHub Repository Variables and click **Run workflow → `sync-config`** (see [Operator Guide](OPERATOR-GUIDE.md#4-changing-the-ai-model-openrouter)).

---

## 4. What You Can Do With **n8n** (Visual AI Automations)

Open **n8n** (`http://localhost:5678` via the USB bridge, or `https://<lab-address>:8443` via Tailscale) to run, customize, or build visual workflows by dragging and connecting blocks.

### Pre-Loaded Starter Workflows (Ready Out of the Box!)
All 7 workflows are **automatically pre-loaded and pre-wired** into n8n — and the first 4 are **already published** as 1-click web forms right on your Launchpad (`http://localhost`) that display the AI's answer directly on the page after you hit Submit:

1. **AI Model Arena (`/form/model-arena`)**
   - Opens a clean web form in your browser where you type one prompt and pick two OpenRouter models (`openrouter/free` vs. `openrouter/auto` by default)—n8n runs both in parallel and shows their answers side by side.
2. **3-Persona Roundtable (`/form/roundtable`)**
   - Type one question and hear from **three contrasting advisors at once**: a *Plain-English Teacher*, a *Skeptical Engineer*, and a *Creative Brainstormer*. Great for big decisions and learning how system prompts work.
3. **Photo Identifier (`/form/photo-id`)**
   - Upload a photo from your computer or phone (a mystery garage part, a backyard plant or bird, a handwritten recipe, a dashboard warning icon, or an error screen) and let `openrouter/auto` vision identify it and suggest next steps.
4. **Web Article Summarizer (`/form/summarizer`)**
   - Paste any public article URL (plus an optional focus question) and Hermes returns 5 crisp bullet points plus a bottom-line takeaway.
5. **Daily Morning Briefing (`morning-briefing.json`)**
   - Click **Execute** in n8n to test anytime—or click **Publish** to run automatically on a schedule (e.g., 7:30 AM), pulling headlines from your favorite RSS feeds and asking Hermes to write a calm, clickbait-free morning digest.
6. **OpenRouter Credit Watchdog (`openrouter-credit-watchdog.json`)**
   - Click **Execute** in n8n anytime to check your OpenRouter spend and remaining balance—with a built-in low-balance alert branch (`< $2.00`) so there are never any billing surprises.
7. **Hermes Starter (`hermes-agent-starter.json`)**
   - Minimal 3-node template showing how any n8n workflow can send a prompt to Hermes over the local private bridge (`http://hermes-agent:8642/v1/chat/completions`).

### Ideas for Custom Automations You Can Build Next
- **Hobby & Deals Watcher:** Poll an RSS feed or webpage daily and ask Hermes to notify you only when a specific topic or item appears.
- **Email / Newsletter Digest:** Connect an inbox via IMAP/Gmail in n8n and have Hermes summarize long newsletters into a weekly Sunday digest.
- **Research-to-Notes Pipeline:** Build a web form where you type a topic → Hermes researches and structures a guide → n8n writes it directly to `/workspace/notes/`.
- **Need help building one?** Just ask Hermes in chat: *"Use your `n8n-workflow-helper` skill to build an n8n workflow that..."*—Hermes will write importable JSON for you!

---

## 5. What You Can Do With Your **Launchpad & Maintenance Tools**

- **One-Click Launchpad (USB Kit):** Bookmark `http://localhost` for live green/red status dots, your private sign-in card (with Show/Hide + Copy), 1-click links to all 4 live AI forms, starter prompts, a 5-Level Quest tracker, and a plain-English start/stop guide saved at `~/ai-lab/FAQ.md`.
- **Safe Experimentation & Backups:** Run **GitHub Actions → Lab Maintain & Upgrade → `upgrade`** anytime to automatically create a backup snapshot of your memories, workflows, and `/workspace` before updating Hermes and n8n to the latest versions.
- **Move Local Anytime:** Outgrow the free cloud server or want to experiment with 100% offline local hardware later? Because everything runs in Docker and backs up to `/mnt/data/backups/`, you can move your entire lab onto a home PC or Proxmox server using [local/README.md](../local/README.md) with the exact same `localhost` URLs.

---

## 6. Where to Go Next

- **Want quick, fun things to try right now?** Open **[Lab Experiments & Prompt Playbook](EXPERIMENTS.md)**.
- **Need step-by-step buttons for importing workflows, switching models, or upgrading?** Open **[Operator Guide](OPERATOR-GUIDE.md)**.
- **Curious how the cloud server, Tailscale tunnel, and Docker stack work under the hood?** Open **[Architecture & Design Guide](ARCHITECTURE.md)**.
- **Want to edit code or add new features to this repository?** Open **[Linux Dev Environment Guide](DEV-ENVIRONMENT.md)**.
