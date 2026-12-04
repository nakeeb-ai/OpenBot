# STATUS

Deployment status of OpenBot and Hermes Agent in this Codespace. Runtime details (exact versions, health results) are filled in by `scripts/health-check.sh` into `SETUP_REPORT.md`.

## What is installed

| Component | Source | Installed by |
| --- | --- | --- |
| OpenBot | This repository mirrors the official github.com/CopilotKit/OpenBot source | Already present; deps installed by `setup.sh` (`bun install`) |
| OpenBot server images | Published images at the tag in `backend-images.env` | `scripts/start.sh` pulls them via `docker compose` |
| Hermes Agent (source) | github.com/NousResearch/hermes-agent (official), cloned into `./hermes-agent` | `setup.sh`, step 3 |
| Hermes Agent (CLI) | Official installer: `curl -fsSL https://hermes-agent.nousresearch.com/install.sh \| bash` | `setup.sh`, step 4 |
| Bun 1.4+ | official bun.sh installer | `setup.sh`, step 2 |
| Docker + Compose | universal devcontainer image + docker-in-docker feature | Codespace creation |

## Ports in use

| Port | Service | Notes |
| --- | --- | --- |
| 3010 | OpenBot app (React/Vite UI) | Forwarded; open in browser |
| 3001 | OpenBot API server (Hono, CopilotKit runtime, auth, audit) | Forwarded (silent) |
| 4100 | agent-computer (Chromium workspace) | Forwarded (silent) |
| 4201/4206 | managed LangGraph Bot | Started by compose |
| 4215 | TypeScript LangGraph engine | Started by compose |
| 4500/4300 | supervisor (Bot computers) | Started by compose |
| 5432 | PostgreSQL | Inside the Codespace only |

## How to start each component

- OpenBot (all services + app): `bash scripts/start-openbot.sh` (background, logs in `openbot-start.log`). Stop: `bash scripts/stop.sh`.
- Hermes CLI: `hermes` (terminal TUI). Messaging gateway: `hermes gateway start`. Diagnostics: `hermes doctor`.

## Secrets you must add as Codespace secrets

Names only; values are never printed, stored in tracked files by automation, or committed. `.env` is gitignored; the setup copies secret values from the Codespace environment into it.

| Secret | Required by | Notes |
| --- | --- | --- |
| `OPENAI_API_KEY` | OpenBot model provider | Or `ANTHROPIC_API_KEY` plus `BOT_PROVIDER=anthropic` in `.env` |
| `ANTHROPIC_API_KEY` | OpenBot (alternative) | See above |
| `MISTRAL_API_KEY` | Hermes (if you pick Mistral as provider) | Optional; pick any provider |
| `OPENROUTER_API_KEY` | Hermes (alternative provider) | Optional |
| `NOUS_PORTAL` | Hermes (alternative) | Or run `hermes setup --portal` OAuth instead of a key |

Not secrets but required, one-time and interactive: a free CopilotKit account sign-in (`npx --yes copilotkit@latest login --device` at the repo root, then `project select`, then `bun scripts/setup-learning.ts`).

## Integration status: Hermes as an OpenBot agent

Not natively supported. Findings:

- OpenBot registers external agents through AG-UI endpoints (see its README, "Bring your own agent": any AG-UI endpoint can be a Bot, and private hosts must be listed in `AGENT_ENDPOINT_ALLOWED_HOSTS`).
- A code search of `NousResearch/hermes-agent` for AG-UI support returned zero results; Hermes has no ACP provider either, and OpenBot has no ACP provider.
- Consequence: the `hermes` binary cannot be registered directly as an OpenBot agent today.
- Workaround if you want it later: run Hermes headless (`hermes` CLI or `hermes gateway`) in this Codespace, and put a small AG-UI adapter in front of it (an HTTP service that speaks the AG-UI protocol and proxies turns to Hermes), then register that endpoint as a Bot with its host listed in `AGENT_ENDPOINT_ALLOWED_HOSTS`.

## Known limitations

- The Codespace has no display. The OpenBot desktop app (Personal Edition, macOS/Windows installers) cannot run here; the headless web/server stack (ports 3010/3001 and the Docker services) is what runs. The agent-computer's Chromium runs headless in Docker.
- CopilotKit `login` is interactive; the `--device` flag makes it work headless (code you enter in any browser).
- The "Intelligence on your own machine" path of OpenBot is a macOS/Docker Desktop preview; this Codespace uses the managed Intelligence path.
- The OpenBot server only starts once it has a CopilotKit Intelligence key it accepts (via the login + `setup-learning` flow) and a model key; until you complete those, `scripts/start.sh` may refuse and the report will show the server as not running.
- Codespace machine size (4-core / 16 GB) is chosen at creation time in the UI; devcontainer files cannot pin it.
- `hermes setup` is an interactive wizard and cannot be completed by automation.

## Verification

Run `bash scripts/health-check.sh` at any time; it rewrites `SETUP_REPORT.md` with current versions and health results.
