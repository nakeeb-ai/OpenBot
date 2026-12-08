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
#   7. starts OpenBot in the background with nohup,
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
  elif grep -qE "^#?[[:space:]]*${key}=[[:space:]]*$" .env; then
    python3 -c '
import re, sys
from pathlib import Path
k, v = sys.argv[1], sys.argv[2]
p = Path(".env")
txt = p.read_text(encoding="utf-8")
txt = re.sub(rf"^#?[ \t]*{re.escape(k)}=[ \t]*$", f"{k}={v}", txt, count=1, flags=re.M)
p.write_text(txt, encoding="utf-8")
' "$key" "$val"
    ok "$key populated in .env (value not printed)"
  else
    printf '\n%s=%s\n' "$key" "$val" >> .env
    ok "$key written to .env (value not printed)"
  fi
}

# Managed CopilotKit Intelligence (headless-friendly path per prompt.txt).
add_env INTELLIGENCE_API_URL "https://api.intelligence.copilotkit.ai"
add_env INTELLIGENCE_GATEWAY_WS_URL "wss://realtime.intelligence.copilotkit.ai"

# Propagate CopilotKit Intelligence key from Codespace secrets (required by server on :3001)
if [ -n "${CPK_INTELLIGENCE_API_KEY:-}" ]; then
  add_env CPK_INTELLIGENCE_API_KEY "$CPK_INTELLIGENCE_API_KEY"
elif [ -n "${INTELLIGENCE_API_KEY:-}" ]; then
  add_env CPK_INTELLIGENCE_API_KEY "$INTELLIGENCE_API_KEY"
else
  warn "CPK_INTELLIGENCE_API_KEY not found. OpenBot server (:3001) requires it; add CPK_INTELLIGENCE_API_KEY as a Codespace secret or run: npx --yes copilotkit@latest login --device && npx --yes copilotkit@latest project select"
fi

if [ -n "${OPENAI_API_KEY:-}" ]; then
  add_env OPENAI_API_KEY "$OPENAI_API_KEY"
elif [ -n "${ANTHROPIC_API_KEY:-}" ]; then
  add_env ANTHROPIC_API_KEY "$ANTHROPIC_API_KEY"
  add_env BOT_PROVIDER "anthropic"
else
  warn "No model key found in the Codespace environment. Add OPENAI_API_KEY (or ANTHROPIC_API_KEY) as a Codespace secret, then re-run: bash setup.sh"
fi

# Allow OpenBot to reach the local Hermes AG-UI adapter
add_env AGENT_ENDPOINT_ALLOWED_HOSTS "${AGENT_ENDPOINT_ALLOWED_HOSTS:-hermes-agui-adapter:8765,localhost:8765,127.0.0.1:8765}"
add_env HERMES_SPACE_URL "${HERMES_SPACE_URL:-https://nakeeb-ai-hermes.hf.space}"

# Optional OpenAI-compatible endpoint settings, team/Hermes keys, and media/publishing keys (values never printed).
for k in OPENAI_BASE_URL BOT_MODEL OPENROUTER_API_KEY GROQ_API_KEY NVIDIA_API_KEY HF_TOKEN MISTRAL_API_KEY PEXELS_API_KEY PIXABAY_API_KEY YOUTUBE_CLIENT_ID YOUTUBE_CLIENT_SECRET YOUTUBE_REFRESH_TOKEN TIKTOK_ACCESS_TOKEN; do
  if [ -n "${!k:-}" ]; then
    add_env "$k" "${!k}"
  fi
done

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
# 7. Start OpenBot in the background (nohup)
# ---------------------------------------------------------------------------
say "Starting OpenBot in the background"
if [ "${SKIP_OPENBOT_START:-}" = "1" ]; then
  warn "SKIP_OPENBOT_START=1, not starting"
else
  if curl -sf -o /dev/null --max-time 3 http://localhost:3010 2>/dev/null; then
    ok "OpenBot app already answering on port 3010"
  else
    nohup bash scripts/start.sh > "$REPO_ROOT/openbot-start.log" 2>&1 < /dev/null &
    echo $! > "$REPO_ROOT/openbot.pid"
    ok "scripts/start.sh launched in background (PID $(cat "$REPO_ROOT/openbot.pid" 2>/dev/null || echo '?'))"
    warn "Image pulls and first start can take several minutes; watch openbot-start.log"
  fi
fi

# ---------------------------------------------------------------------------
# 8. Health checks + report
# ---------------------------------------------------------------------------
bash "$REPO_ROOT/scripts/health-check.sh" || true

say "Setup done. Read SETUP_REPORT.md and STATUS.md for details."
