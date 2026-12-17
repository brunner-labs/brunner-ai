# Welcome to Your Personal Cloud AI Lab

*Print this 1-page quick-start card, fill in the 4 blanks below, and keep it next to your computer.*

---

## Your Private Lab Details

| Item | USB Gift Bridge (`bash unwrap.sh`) | Direct Tailscale App |
| --- | --- | --- |
| **Launchpad / Home** | `http://localhost` *(or `:8080`)* | *(bookmark links below)* |
| **Hermes Agent Web UI** | `http://localhost:9119` | `https://________________________` |
| **n8n Automations** | `http://localhost:5678` | `https://___________________:8443` |
| **Sign-In / Account** | *Automatic via USB bridge* | `GitHub: ________________________` |
| **Tech Support / Credits** | `Call / Text: _____________________________________________` | |

> **Remember:** Everything stays private to your encrypted **Tailscale** network. If using the **USB Gift Bridge**, just leave Docker running and open `http://localhost` (no host VPN needed). If connecting directly with the Tailscale app on another device, make sure Tailscale is switched **On** first.

---

## 5 Fun Things to Try in Your First 15 Minutes

1. **Introduce Yourself to Hermes (Persistent Memory)**
   - Open your **Hermes Web UI** link above and say:
     *"Hi Hermes! Here are a few of my hobbies and projects I'd love help with... Please remember these and use your `ai-lab-tutor` skill whenever I ask how AI works."*
   - Hermes saves memories on your dedicated 75 GB disk, so it remembers you across sessions.

2. **Compare Two AI Models Side by Side (Model Arena)**
   - Open **n8n** (`:8443`), click **Create Workflow → ⋮ → Import from File**, and import `model-arena.json`.
   - Attach your OpenRouter key once, click **Test workflow**, enter one question, and compare two models side by side!

3. **Summarize Any Web Article in Seconds**
   - Import `url-article-summarizer.json` in n8n, paste any long news story or how-to article URL, and let Hermes turn it into 5 crisp bullet points.

4. **Try Switching AI Models (No Terminal Needed)**
   - By default, your lab runs on **`openrouter/free`** (zero cost!).
   - Whenever you want to try a bigger model, open the GitHub repo → **Settings → Secrets and variables → Actions → Variables** → change `OPENROUTER_MODEL` → then run **Actions → Lab Maintain & Upgrade → `sync-config`**.

5. **Text Your AI Lab from Your Phone (Optional)**
   - Set up a private Telegram bot (see [Operator Guide](OPERATOR-GUIDE.md#6-optional-message-your-ai-lab-from-your-phone-telegram)) so you can message your own AI assistant from anywhere while keeping all data on your private cloud disk.

---

## Good to Know

- **Shared Drop Folder (`/workspace`):** Both Hermes and n8n share `/workspace` (`/workspace/inbox` and `/workspace/notes`) on your 75 GB persistent disk for saving summaries, notes, and documents.
- **Safe to Experiment:** Your lab is backed up automatically before every upgrade (**Actions → Lab Maintain & Upgrade → `upgrade`**). You can't break anything permanently—have fun exploring!
