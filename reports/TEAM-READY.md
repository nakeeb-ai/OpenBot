# TEAM-READY Report — OpenBot + Hermes Space + Autonomous Studio & Channels

Generated: 2026-12-08  
Repos audited: `nakeeb-ai/OpenBot` (`main`, base `22de411be` / `5ae9e74`) & `nakeeb-ai/hermes` (`Running on ZERO`, commit `d567525`)

---

## 1. OpenBot Core Verification (Reverse Order: UI → Server → Docker → Secrets → Tools → Source)

| Check | Result | Fix applied | Still blocked (why) |
| --- | --- | --- | --- |
| **UI (`:3010`)** | **DOWN** in Codespace report (`HTTP 000000` bug masked `not running`) | Fixed `scripts/health-check.sh` curl `000000` double-append bug so it accurately reports `not running` vs real HTTP code. | Blocked in Codespace until `:3001` server starts (`scripts/start.sh` exits at step 2/4 when `:3001` fails). Cannot run live Docker in this sandbox VM (no Docker daemon). |
| **Server (`:3001`)** | **RESTARTING** (`server never answered as OpenBot on port 3001`) | Fixed `setup.sh` `add_env()` duplicate-key bug (now replaces empty `KEY=` lines in place instead of appending duplicates) and added `CPK_INTELLIGENCE_API_KEY` + `AGENT_ENDPOINT_ALLOWED_HOSTS` propagation into `.env` and `docker-compose.yml`. Added automatic `docker compose logs --tail=50 server` capture in `scripts/health-check.sh` and CI. | Blocked until `CPK_INTELLIGENCE_API_KEY` and `OPENAI_API_KEY` (or `ANTHROPIC_API_KEY` + `BOT_PROVIDER=anthropic`) are added as Codespace secrets (or obtained via `npx --yes copilotkit@latest login --device && npx --yes copilotkit@latest project select`) and `bash setup.sh` is re-run inside the Codespace. |
| **Docker (Compose services)** | 6/7 services running in Codespace report (`agent-computer`, `agent-langgraph-agui`, `agent-langgraph-ts`, `object-storage`, `postgres`, `supervisor`); `server` restarting | Added `hermes-agui-adapter` service (`:8765`) with healthcheck and `AGENT_ENDPOINT_ALLOWED_HOSTS` wiring in `docker-compose.yml`. | Live `docker compose up` + `bash scripts/health-check.sh` must be executed in the Codespace (this sandbox VM has no Docker daemon). |
| **Secrets** | Missing `OPENAI_API_KEY` (or `ANTHROPIC_API_KEY`) and `CPK_INTELLIGENCE_API_KEY` in `SETUP_REPORT-latest.md` | Updated `setup.sh`, `scripts/health-check.sh`, and `.github/workflows/codespace-setup-verify.yml` to propagate and audit all required secret names (never printing values). | User must add the secret names listed in Section 6 to Codespace / GitHub Actions secrets. |
| **Tools** | `bun 1.4.5`, `docker 29.4.2`, `compose 5.1.3`, `hermes v0.23.6` verified installed in Codespace; `ffmpeg`, `python3`, `node`, `fastapi`, `httpx`, `pillow`, `edge-tts`, `numpy` verified in sandbox | Added `hermes doctor` check to `scripts/health-check.sh`. | Run `hermes doctor` inside the Codespace to confirm local Hermes CLI provider auth. |
| **Source** | Inspected `setup.sh`, `docker-compose.yml`, `scripts/health-check.sh`, `scripts/start-openbot.sh`, `.env.example`, `.github/workflows/codespace-setup-verify.yml` | All code fixes applied cleanly; all bash/Python syntax & automated unit/integration tests pass. | Pending user diff approval before pushing to `main`. |

---

## 2. Hermes Space (`nakeeb-ai/hermes`) & AG-UI Adapter Bridge

### Hermes Space Live Fixes (Verified `Running on ZERO`)
- **Fixed & deployed to `nakeeb-ai/hermes-auto-space` → `nakeeb-ai/hermes` (`d567525`)**:
  1. Migrated `README.md` from `sdk: docker` (blocked on ZeroGPU without PRO) to `sdk: gradio` (`5.29.0`, `$0` ZeroGPU).
  2. Added `app.py`, `requirements.txt`, `packages.txt` with iframe-safe in-app `HERMES_WEB_PASSWORD` gate, `@spaces.GPU` hook, managed `hermes gateway` supervisor, and runtime editable install of `NousResearch/hermes-agent` (avoiding `setup.py` wheel-build block).
  3. Fixed CI workflow README overwrite, `Dockerfile` `tini-shim.sh` & 40-char `upstream.lock` SHAs, `boot_hook.sh` / `entrypoint.sh` writable paths, `sync_free_models.py --output` + safe pricing parse, `apex_memory.py` embedding model + mixed-dim `np.dot` guard, `voice.py` allowlist & MP3 fallback, and `check_secrets.sh` ripgrep flags.
  4. Cleared `memory.provider: ""` in `overlay/config.template.yaml` (resolving `'apex' not in plugin catalog` warning).
  5. Updated default & fallback models to live verified OpenRouter `:free` IDs (`nvidia/nemotron-3-ultra-550b-a55b:free`, `nvidia/nemotron-3.5-super-vl:free`, `google/gemma-4-31b-it:free`, `openrouter/free`).

### AG-UI Adapter + Mistral Planner/Reviewer Task Board (`services/hermes-agui-adapter/`)
- **Verified locally via FastAPI `TestClient`**:
  - `GET /health` → `200 OK` (`status: "ok"`, `hermes_space_url: "https://nakeeb-ai-hermes.hf.space"`, secret presence booleans only).
  - `POST /agui` → `200 OK` SSE stream emitting valid AG-UI sequence: `RUN_STARTED` → `TEXT_MESSAGE_START` → `TEXT_MESSAGE_CONTENT` → `TEXT_MESSAGE_END` → `RUN_FINISHED`.
  - `POST /tasks` → `200 OK` Mistral Planner → Hermes Builder → Mistral Reviewer loop completed with `status: "DONE"` (`rounds_executed: 1`, hard safety cap `max_rounds <= 5`).
  - Helper script added: `scripts/register-hermes-bot.py`.

---

## 3. Autonomous Film Studio (`pipelines/film-studio/`)

- **Agents & Task Board**: `showrunner`, `screenwriter`, `storyboard_art_director`, `voice`, `editor`, `qc_distributor` with explicit DONE criteria per stage.
- **End-to-End Pilot Run Verified (`pilot-signal-at-dawn`)**:
  - Command: `python3 pipelines/film-studio/run_studio.py --project-id pilot-signal-at-dawn --max-seconds 60`
  - Output: `review/pilot-signal-at-dawn/pilot-signal-at-dawn.mp4` + `.srt` + `script.json` + `qc_report.json` + `task_board.json`
  - QC Gate: **PASSED (6/6)** — `1920x1080` H.264 + AAC audio mix (free Edge TTS + procedural royalty-free ambient score), duration `28.93s` (`<= 60s`), `980,760` bytes, aligned SRT subtitles present.

---

## 4. Autonomous Faceless YouTube + TikTok Channels (`pipelines/faceless-channels/`)

- **End-to-End Dry-Run Pilot Verified (`pilot-daily-001`)**:
  - Command: `python3 pipelines/faceless-channels/run_channel.py --dry-run --run-id pilot-daily-001`
  - YouTube 16:9 (`1920x1080`, `22.42s`) + `1280x720` Pillow thumbnail + `seo.json` (with mandatory AI content disclosure) → `publish/youtube/pilot-daily-001/` (`status: DRY_RUN_STAGED`, `uploaded: false`).
  - TikTok 9:16 (`1080x1920`, `22.42s`) + `caption.txt` + `.srt` → `publish/tiktok/pilot-daily-001/` (`status: STAGED_FOR_ONE_TAP_POSTING`, `uploaded: false`, honestly noting TikTok Content Posting API requires approved credentials).
  - Daily run report written: `reports/channel-run-2026-12-08.md`.
  - Daily schedule added: `.github/workflows/daily-channels.yml` (`09:00 UTC`) + `scripts/install-channels-cron.sh`.

---

## 5. Exact Secrets & Manual Decisions Needed (Names Only — Never Values)

### Required to bring OpenBot `:3001` + `:3010` online in your Codespace
1. `OPENAI_API_KEY` *(or `ANTHROPIC_API_KEY` + `BOT_PROVIDER=anthropic`, or OpenRouter via `OPENAI_BASE_URL=https://openrouter.ai/api/v1` + `OPENAI_API_KEY`)*
2. `CPK_INTELLIGENCE_API_KEY` *(or run once in Codespace: `npx --yes copilotkit@latest login --device && npx --yes copilotkit@latest project select && bun scripts/setup-learning.ts`)*

### Required for live Hermes Space + Mistral Planner/Reviewer team
3. `HF_TOKEN`
4. `MISTRAL_API_KEY`
5. `HERMES_SPACE_URL` *(defaults to `https://nakeeb-ai-hermes.hf.space`)*

### Optional for live free LLMs, stock visuals & YouTube unlisted publishing
6. `OPENROUTER_API_KEY` *(free `:free` scripts/fallback)*
7. `PEXELS_API_KEY`, `PIXABAY_API_KEY` *(free stock media)*
8. `YOUTUBE_CLIENT_ID`, `YOUTUBE_CLIENT_SECRET`, `YOUTUBE_REFRESH_TOKEN` *(enables unlisted-first YouTube Data API v3 upload)*
9. `TIKTOK_ACCESS_TOKEN` *(optional; without it, TikTok videos stage cleanly in `publish/tiktok/` for one-tap posting)*

### Decisions / Next Steps
1. **Review the git diff** and confirm if you want me to commit & push these changes to `nakeeb-ai/OpenBot` (`main`).
2. **In your Codespace** (after adding the secrets above and pulling `main`), run:
   ```bash
   bash setup.sh
   bash scripts/start-openbot.sh
   bash scripts/health-check.sh
   ```
