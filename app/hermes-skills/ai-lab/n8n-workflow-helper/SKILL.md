---
name: n8n-workflow-helper
description: Helps design, troubleshoot, and generate importable n8n workflow JSONs wired to this AI lab's Hermes Agent and OpenRouter endpoints.
version: 1.0.0
---

# n8n Workflow Helper

Use this skill when the user wants to build, modify, or debug an n8n workflow in this AI lab.

## Local Lab Wiring Facts

- **Hermes OpenAI-compatible API (from inside n8n):** `http://hermes-agent:8642/v1/chat/completions`
  - Auth: HTTP Header Auth (`Authorization: Bearer <HERMES_API_KEY>`)
  - Model field: `"hermes-agent"`
- **OpenRouter direct API (from inside n8n):** `https://openrouter.ai/api/v1/chat/completions`
  - Auth: HTTP Header Auth (`Authorization: Bearer <OPENROUTER_API_KEY>`)
- **Shared files folder (accessible to both Hermes and n8n):** `/workspace` (backed by persistent storage).

## How to Help

1. Keep workflows simple and readable—prefer built-in core n8n nodes (`manualTrigger`, `formTrigger`, `scheduleTrigger`, `httpRequest`, `code`, `if`, `rssFeedRead`, `readWriteFile`) so imports never fail on missing community packages.
2. Never hardcode API keys in workflow JSON; always reference n8n Credentials (`httpHeaderAuth`).
3. When outputting an importable workflow, provide valid JSON plus a 3-step checklist of which credential(s) to attach after importing.
