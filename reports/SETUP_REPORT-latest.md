# Setup report

Generated: 2026-12-04T22:21:13Z

## Components

| Check | Result |
| --- | --- |
| OpenBot (this repo) | 5ae9e74 |
| OpenBot dependencies | installed |
| OpenBot app (3010) | HTTP 000000 on :3010 |
| OpenBot server (3001) | HTTP 000000 on :3001 |
| OpenBot docker services | agent-computer: running;agent-langgraph-agui: running;agent-langgraph-ts: running;object-storage: running;postgres: running;server: restarting;supervisor: running; |
| hermes-agent clone | f7373501 |
| hermes CLI | Hermes Agent v0.23.6 (2026.9.24) · stable · local a6d60eda2aa6 |
| bun | 1.4.5 |
| docker | Docker version 29.4.2, build 055a478 |
| docker compose | 5.1.3 |

## Missing secrets (names only, values are never printed)

OPENAI_API_KEY (or ANTHROPIC_API_KEY) 

## Next manual steps

1. If model or Intelligence steps are pending, see STATUS.md.
2. Interactive CopilotKit sign-in (headless device flow, run at the repo root):
   npx --yes copilotkit@latest login --device
   npx --yes copilotkit@latest project select
   bun scripts/setup-learning.ts
3. Hermes provider: run hermes setup (or hermes setup --portal for Nous Portal OAuth) once.
