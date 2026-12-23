# AI Lab Experiments & Prompt Playbook

A non-technical menu of fun, practical experiments to try in your private AI Lab—organized by curiosity and everyday home projects. Text workflows default to `openrouter/free` (zero credits needed), Photo Identifier defaults to `openrouter/auto` (pennies per photo), and you can switch to other models anytime to compare!

---

## 1. The 5-Level AI Lab Quest

Track your progress right on the Launchpad (`http://localhost`) or check these off as you explore:

- [ ] **Level 1 — Teach Hermes About You:** Introduce yourself, share 3 hobbies or ongoing projects, and ask Hermes to remember them. Come back tomorrow and ask, *"What do you remember about my projects?"*
- [ ] **Level 2 — Run the Model Arena:** Open **AI Model Arena** right from your Launchpad (`http://localhost:5678/form/model-arena`) and ask a tricky question or riddle to compare two different AI models side by side.
- [ ] **Level 3 — Try a Fun Form Workflow:** Open **Photo Identifier** (`/form/photo-id`, upload a photo from your garage, yard, or kitchen) or **3-Persona Roundtable** (`/form/roundtable`, hear 3 contrasting viewpoints on one question) and read the answer right on the page.
- [ ] **Level 4 — Teach Hermes a Custom Skill:** Ask Hermes to create and save a brand-new skill tailored to one of your favorite hobbies—then test it in a brand-new chat!
- [ ] **Level 5 — Automate While You Sleep:** Open **Daily Morning Briefing** in n8n, swap in your favorite RSS feeds, and click **Publish** — or connect Telegram so you can text your AI lab from your phone.

---

## 2. Fun Copy-Paste Prompts for Hermes Agent

### Home, Garage & DIY Projects
- *"I want to build or fix [describe project]. Give me a realistic weekend plan, a tool & parts checklist, and the top 3 rookie mistakes to avoid."*
- *"Save that parts checklist to `/workspace/notes/weekend-project.md` so I can refer back to it later."*
- *"Explain how to safely troubleshoot [appliance / lawn mower / breaker / car symptom] step by step before calling a technician."*

### Kitchen & Recipes
- *"Here's what I have in the fridge and pantry: [list 5–6 ingredients]. Give me 3 dinner ideas—one quick 20-minute meal, one comfort food, and one creative surprise."*
- *"Scale this recipe from 4 servings to 2, convert everything to standard US measurements, and highlight any easy substitutions."*

### Learning & Curiosity (Uses Built-In `ai-lab-tutor` Skill)
- *"Use your `ai-lab-tutor` skill to explain what 'temperature', 'tokens', and 'context window' mean using everyday workshop analogies."*
- *"Pick a fascinating topic in [history / astronomy / woodworking / electronics] and quiz me one question at a time—adjust the difficulty based on my answers."*
- *"Explain how [quantum computing / heat pumps / GPS satellites / solar inverters] actually work without any jargon."*

### Teaching Hermes a Brand-New Skill (Hermes's Superpower!)
- *"Create a new custom skill in your skills folder called `[my-hobby-helper]` that always responds with practical tips, safety reminders, and budget-friendly tool suggestions when I ask about [your hobby]."*
- *"List all the skills you currently know how to use."*

### Building New Automations (Uses Built-In `n8n-workflow-helper` Skill)
- *"Use your `n8n-workflow-helper` skill to design a simple n8n workflow that fetches [your favorite RSS feed or weather API] and asks you to summarize it."*

---

## 3. Fun Experiments to Run in n8n (Pre-Loaded!)

| Workflow | Experiment to Try |
| --- | --- |
| **`model-arena.json`** | Ask a trick logic puzzle or creative writing prompt and compare `openrouter/free` vs. `openrouter/auto` (or any two model slugs from [openrouter.ai/models](https://openrouter.ai/models)). |
| **`three-persona-roundtable.json`** | Ask a real decision you're mulling over (buying a tool, planning a trip, upgrading a computer) and compare the **Teacher**, **Skeptical Engineer**, and **Creative Brainstormer**. |
| **`photo-identifier.json`** | Snap a photo of a mystery bolt/part, a backyard plant, a handwritten recipe card, or a confusing dashboard warning light and see what the vision model spots. |
| **`url-article-summarizer.json`** | Paste a long 20-minute article or technical guide and ask a focused follow-up question like *"What does this mean for a homeowner?"* |
| **`morning-briefing.json`** | Swap the two RSS feed URLs for your favorite local news, sports, or hobby blogs and run a test briefing. |
| **`openrouter-credit-watchdog.json`** | Run anytime to check exact API spend in dollars (usually fractions of a cent per prompt!). |

---

## 4. Prompt Tricks Worth Knowing

1. **Give AI a Role:** *"Act as a retired master electrician explaining this to a careful homeowner"* produces dramatically better answers than a generic question.
2. **Ask for Critique First:** After getting an answer, ask *"Now play devil's advocate—what might be wrong or missing in that plan?"*
3. **Ask for Format:** Tell Hermes *"Reply as a 5-item checklist"*, *"Make a comparison table"*, or *"Keep it under 100 words."*
4. **Iterate, Don't Start Over:** Treat Hermes like a collaborator—reply with *"Good, now make step 2 simpler and cheaper"* instead of re-typing the whole prompt.
