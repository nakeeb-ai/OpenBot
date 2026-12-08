#!/usr/bin/env bash
# OpenBot + Hermes Agent: one-shot installer for the Codespace on nakeeb-ai/OpenBot.
#
# The OpenBot source IS this repository, so this script:
#   1. checks base tools (Docker, Compose),
#   2. installs Bun 1.4+ if missing,
#   3. clones official NousResearch/hermes-agent into ./hermes-agent (gitignored),
#   4. installs the Hermes CLI via the official installer,
#   5. prepares .env from .env.example plus Codespace secrets (values never printed),
#   6. runs bun install,
#   7. starts OpenBot (and, when a Telegram token is wired, the Hermes gateway)
#      under scripts/supervisor.sh so both restart on crash,
#   8. runs health checks and writes SETUP_REPORT.md.
#
# Runs automatically on Codespace creation (via .devcontainer/devcontainer.json).
# Idempotent: re-run any time with `bash setup.sh` (e.g. after adding secrets).
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$REPO_ROOT"

LOG="$REPO_ROOT/setup.log"
HERMES_DIR="$REPO_ROOT/hermes-agent"

export PATH="$HOME/.bun/bin:$HOME/.local/bin:$HOME/.hermes/bin:$HOME/bin:$PATH"

say()  { printf '\n==> %s\n' "$*"; }
ok()   { printf '[OK]   %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*"; }
fail() { printf '[FAIL] %s\n' "$*"; }

touch "$LOG"
exec > >(tee -a "$LOG") 2>&1

say "OpenBot + Hermes Codespace setup starting: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"

# ---------------------------------------------------------------------------
# 1. Base tools (universal devcontainer image + docker-in-docker feature)
# ---------------------------------------------------------------------------
say "Checking base tools"
for c in git node npm python3 docker; do
  if command -v "$c" >/dev/null 2>&1; then
    ok "$c: $("$c" --version 2>&1 | head -n1)"
  else
    warn "$c not found"
  fi
done
if docker compose version >/dev/null 2>&1; then
  ok "docker compose: $(docker compose version --short 2>/dev/null || echo present)"
else
  fail "docker compose is not available; scripts/start.sh needs it"
fi

# ---------------------------------------------------------------------------
# 2. Bun 1.4+ (OpenBot pins Bun 1.4.x in package.json)
# ---------------------------------------------------------------------------
if command -v bun >/dev/null 2>&1; then
  ok "bun already installed: $(bun --version)"
else
  say "Installing Bun (official installer)"
  if curl -fsSL https://bun.sh/install | bash; then
    export PATH="$HOME/.bun/bin:$PATH"
    ok "bun installed: $(bun --version 2>/dev/null || echo unknown)"
  else
    fail "Bun installer failed"
  fi
fi

# ---------------------------------------------------------------------------
# 3. Clone the official Hermes Agent repository
# ---------------------------------------------------------------------------
if [ -d "$HERMES_DIR/.git" ]; then
  ok "hermes-agent already cloned"
else
  say "Cloning https://github.com/NousResearch/hermes-agent.git"
  git clone --depth 1 https://github.com/NousResearch/hermes-agent.git "$HERMES_DIR" \
    && ok "cloned into $HERMES_DIR" || fail "git clone hermes-agent failed"
fi
ok "hermes-agent HEAD: $(git -C "$HERMES_DIR" rev-parse --short HEAD 2>/dev/null || echo unknown)"
ok "OpenBot (this repo) HEAD: $(git rev-parse --short HEAD 2>/dev/null || echo unknown)"

# ---------------------------------------------------------------------------
# 4. Hermes Agent CLI: official installer (headless/terminal use)
# ---------------------------------------------------------------------------
if command -v hermes >/dev/null 2>&1; then
  ok "hermes already installed: $(command -v hermes)"
else
  say "Installing Hermes Agent (official installer from its README)"
  if curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash; then
    export PATH="$HOME/.hermes/bin:$HOME/.local/bin:$HOME/bin:$PATH"
    ok "hermes installer finished"
  else
    fail "Hermes installer failed (see setup.log)"
  fi
fi
if command -v hermes >/dev/null 2>&1; then
  HERMES_VER="$(timeout 120 hermes --version 2>&1 | head -n1 || echo 'version check failed')"
  ok "hermes CLI responds: ${HERMES_VER}"
else
  warn "hermes binary not on PATH yet; open a new terminal or run: source ~/.bashrc"
fi

# ---------------------------------------------------------------------------
# 5. .env: base file + managed Intelligence addresses + Codespace secrets
# ---------------------------------------------------------------------------
say "Preparing .env"
[ -f .env ] || cp .env.example .env

add_env() {
  local key="$1" val="$2"
  if grep -qE "^${key}=.+" .env; then
    ok "$key already set in .env"
  else
    printf '\n%s=%s\n' "$key" "$val" >> .env
    ok "$key written to .env (value not printed)"
  fi
}

# Managed CopilotKit Intelligence (headless-friendly path per prompt.txt).
add_env INTELLIGENCE_API_URL "https://api.intelligence.copilotkit.ai"
add_env INTELLIGENCE_GATEWAY_WS_URL "wss://realtime.intelligence.copilotkit.ai"

if [ -n "${OPENAI_API_KEY:-}" ]; then
  add_env OPENAI_API_KEY "$OPENAI_API_KEY"
elif [ -n "${ANTHROPIC_API_KEY:-}" ]; then
  add_env ANTHROPIC_API_KEY "$ANTHROPIC_API_KEY"
  add_env BOT_PROVIDER "anthropic"
else
  warn "No model key found in the Codespace environment. Add OPENAI_API_KEY (or ANTHROPIC_API_KEY) as a Codespace secret, then re-run: bash setup.sh"
fi

# Optional OpenAI-compatible endpoint settings and extra provider keys (values never printed).
# Works with OpenRouter, Groq, NVIDIA NIM, Hugging Face router, or any /v1 gateway:
#   OPENAI_BASE_URL=https://openrouter.ai/api/v1   BOT_MODEL=provider/model-name
for k in OPENAI_BASE_URL BOT_MODEL OPENROUTER_API_KEY GROQ_API_KEY NVIDIA_API_KEY HF_TOKEN MISTRAL_API_KEY; do
  if [ -n "${!k:-}" ]; then
    add_env "$k" "${!k}"
  fi
done

# --- Telegram wiring: the Hermes gateway owns the bot connection ------------
# The token lives only in ~/.hermes/.env (outside the repo, chmod 600); it is never
# printed, written to a tracked file, or committed. OpenBot never reads it: OpenBot
# talks to Hermes as its backend agent, and Hermes long-polls Telegram.
TELEGRAM_ENABLED=0
HERMES_ENV_FILE="$HOME/.hermes/.env"
TELEGRAM_TOKEN_VALUE="${HERMES_TELEGRAM_BOT_TOKEN:-${TELEGRAM_BOT_TOKEN:-}}"
if [ -n "$TELEGRAM_TOKEN_VALUE" ]; then
  mkdir -p "$HOME/.hermes"
  touch "$HERMES_ENV_FILE"
  if grep -qE '^TELEGRAM_BOT_TOKEN=.' "$HERMES_ENV_FILE"; then
    ok "Telegram token already present in ~/.hermes/.env (value not printed)"
  else
    printf '\nTELEGRAM_BOT_TOKEN=%s\n' "$TELEGRAM_TOKEN_VALUE" >> "$HERMES_ENV_FILE"
    ok "Telegram token written to ~/.hermes/.env (value not printed)"
  fi
  chmod 600 "$HERMES_ENV_FILE"
  TELEGRAM_ENABLED=1
else
  warn "HERMES_TELEGRAM_BOT_TOKEN not set; Telegram wiring skipped. Add it as a Codespace secret, then re-run: bash setup.sh"
fi

# ---------------------------------------------------------------------------
# 6. Install dependencies and build
# ---------------------------------------------------------------------------
say "bun install"
if command -v bun >/dev/null 2>&1; then
  bun install && ok "bun install finished" || fail "bun install failed (see setup.log)"
else
  fail "bun not available; skipping bun install"
fi

# ---------------------------------------------------------------------------
# 7. Start services under the supervisor (restart on crash, no terminal needed)
# ---------------------------------------------------------------------------
say "Starting OpenBot (and the Hermes gateway when Telegram is wired) under scripts/supervisor.sh"
if [ "${SKIP_OPENBOT_START:-}" = "1" ]; then
  warn "SKIP_OPENBOT_START=1, not starting"
elif [ "${SKIP_SUPERVISOR_START:-}" = "1" ]; then
  warn "SKIP_SUPERVISOR_START=1, not starting"
else
  bash "$REPO_ROOT/scripts/supervisor.sh" start openbot
  if [ "$TELEGRAM_ENABLED" = "1" ]; then
    bash "$REPO_ROOT/scripts/supervisor.sh" start hermes-gateway
  fi
  bash "$REPO_ROOT/scripts/supervisor.sh" status || true
fi

# ---------------------------------------------------------------------------
# 8. Health checks + report
# ---------------------------------------------------------------------------
bash "$REPO_ROOT/scripts/health-check.sh" || true

say "Setup done. Read SETUP_REPORT.md and STATUS.md for details."
