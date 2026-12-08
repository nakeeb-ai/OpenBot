# STATUS

Deployment status of **OpenBot**, **Hermes Space AG-UI Adapter**, **Autonomous Film Studio**, and **Faceless YouTube/TikTok Channels** in this Codespace (`nakeeb-ai/OpenBot`).

## What is installed & built

| Component | Source / Path | Notes |
| --- | --- | --- |
| OpenBot | `nakeeb-ai/OpenBot` (`main`) | Deps via `bun install`; Docker images pinned in `backend-images.env` |
| Hermes Space (Live) | `https://huggingface.co/spaces/nakeeb-ai/hermes` | Running on **ZeroGPU ($0)** (`sdk: gradio`), commit `d567525`, live OpenRouter `:free` default `nvidia/nemotron-3-ultra-550b-a55b:free`, `memory.provider: ""` |
| Hermes AG-UI Adapter | `services/hermes-agui-adapter/` (port `8765`) | FastAPI AG-UI SSE bridge (`/agui`, `/health`) + Mistral Planner/Reviewer + Hermes Builder task board (`/tasks`) with max-round safety cap |
| Autonomous Film Studio | `pipelines/film-studio/run_studio.py` | 6-agent free/OSS pipeline (`showrunner`, `screenwriter`, `storyboard_art_director`, `voice`, `editor`, `qc_distributor`) → 1080p MP4 + SRT in `review/` |
| Faceless Channels | `pipelines/faceless-channels/run_channel.py` | Free trend → script → Edge TTS → 16:9 & 9:16 FFmpeg MP4 + thumbnail + AI-disclosed SEO → YouTube unlisted OAuth2 / TikTok `publish/tiktok/` staging |
| Daily Scheduler | `.github/workflows/daily-channels.yml`, `scripts/install-channels-cron.sh` | Daily `09:00 UTC` run + per-day `reports/channel-run-YYYY-MM-DD.md` |

## Ports in use

| Port | Service | Notes |
| --- | --- | --- |
| 3010 | OpenBot app (React/Vite UI) | Starts after `:3001` is healthy |
| 3001 | OpenBot API server (Hono, CopilotKit runtime) | Requires `CPK_INTELLIGENCE_API_KEY` + model key |
| 8765 | Hermes AG-UI Adapter (FastAPI) | Added to `docker-compose.yml` & `AGENT_ENDPOINT_ALLOWED_HOSTS` |
| 4100 | agent-computer (Chromium workspace) | Started by compose |
| 4201/4206 | managed LangGraph Bot | Started by compose |
| 4215 | TypeScript LangGraph engine | Started by compose |
| 4500/4300 | supervisor (Bot computers) | Started by compose |
| 5432 | PostgreSQL | Inside Compose network |

## Required Codespace / GitHub Actions Secrets (names only)

| Secret Name | Required By | Purpose |
| --- | --- | --- |
| `OPENAI_API_KEY` | OpenBot server (`:3001`) | Model provider (or `ANTHROPIC_API_KEY` + `BOT_PROVIDER=anthropic`, or OpenRouter via `OPENAI_BASE_URL`) |
| `CPK_INTELLIGENCE_API_KEY` | OpenBot server (`:3001`) | **Required** — server refuses to start without it (or run `npx --yes copilotkit@latest login --device && npx --yes copilotkit@latest project select`) |
| `HF_TOKEN` | Hermes AG-UI Adapter (`:8765`) | Access private HF Space `nakeeb-ai/hermes` |
| `MISTRAL_API_KEY` | Hermes AG-UI Adapter (`:8765`) | Mistral Planner & QC Reviewer loop |
| `HERMES_SPACE_URL` | Hermes AG-UI Adapter (`:8765`) | Defaults to `https://nakeeb-ai-hermes.hf.space` |
| `OPENROUTER_API_KEY` | Hermes / Studio / Channels (optional) | Free `:free` LLM scripts & fallback |
| `PEXELS_API_KEY` / `PIXABAY_API_KEY` | Faceless Channels (optional) | Free stock visuals (Pillow renderer fallback works without them) |
| `YOUTUBE_CLIENT_ID`, `YOUTUBE_CLIENT_SECRET`, `YOUTUBE_REFRESH_TOKEN` | Faceless Channels (optional) | Unlisted-first YouTube Data API v3 upload |
| `TIKTOK_ACCESS_TOKEN` | Faceless Channels (optional) | Without it, videos stage cleanly in `publish/tiktok/` for one-tap posting |

## Verification

- Health check: `bash scripts/health-check.sh`
- Full team readiness report: `reports/TEAM-READY.md`
