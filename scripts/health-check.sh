#!/usr/bin/env bash
# Health checks for the OpenBot + Hermes Codespace, and SETUP_REPORT.md writer.
# Safe to run any time: bash scripts/health-check.sh
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPORT="$REPO_ROOT/SETUP_REPORT.md"
export PATH="$HOME/.bun/bin:$HOME/.local/bin:$HOME/.hermes/bin:$HOME/bin:$PATH"

RESULT_OPENBOT_APP="not running"
RESULT_OPENBOT_SERVER="not running"
RESULT_COMPOSE="unknown"

if command -v curl >/dev/null 2>&1; then
  code_app="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://localhost:3010 2>/dev/null || echo 000)"
  [ "$code_app" != "000" ] && RESULT_OPENBOT_APP="HTTP $code_app on :3010"
  code_srv="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://localhost:3001/ 2>/dev/null || echo 000)"
  [ "$code_srv" != "000" ] && RESULT_OPENBOT_SERVER="HTTP $code_srv on :3001"
fi

if command -v docker >/dev/null 2>&1 && docker compose ps >/dev/null 2>&1; then
  RESULT_COMPOSE="$(docker compose ps --format '{{.Service}}: {{.State}}' 2>/dev/null | tr '\n' '; ' || echo unknown)"
fi

HERMES_STATUS="not found"
if command -v hermes >/dev/null 2>&1; then
  HERMES_STATUS="$(timeout 60 hermes --version 2>&1 | head -n1 || echo 'installed, version check failed')"
fi

BUN_STATUS="$(command -v bun >/dev/null 2>&1 && bun --version || echo 'not found')"
DOCKER_STATUS="$(command -v docker >/dev/null 2>&1 && docker --version || echo 'not found')"
COMPOSE_STATUS="$(docker compose version --short 2>/dev/null || echo 'not found')"

SUPERVISOR_STATUS="not running"
if bash "$REPO_ROOT/scripts/supervisor.sh" status > "$REPO_ROOT/.logs/supervisor-status.txt" 2>/dev/null; then
  SUPERVISOR_STATUS="all services running"
else
  SUPERVISOR_STATUS="$(head -n 1 "$REPO_ROOT/.logs/supervisor-status.txt" 2>/dev/null || echo 'not running')"
fi

HERMES_GATEWAY_STATUS="not running"
GATEWAY_PID="$(pgrep -f 'hermes gateway run' 2>/dev/null | head -n1 || true)"
[ -n "$GATEWAY_PID" ] && HERMES_GATEWAY_STATUS="running (pid $GATEWAY_PID)"

TELEGRAM_TOKEN="not configured"
if [ -f "$HOME/.hermes/.env" ] && grep -qE '^TELEGRAM_BOT_TOKEN=.' "$HOME/.hermes/.env" 2>/dev/null; then
  TELEGRAM_TOKEN="configured in ~/.hermes/.env (value never printed)"
fi

MISSING_SECRETS=""
[ -n "${OPENAI_API_KEY:-}" ] || [ -n "${ANTHROPIC_API_KEY:-}" ] || MISSING_SECRETS="${MISSING_SECRETS}OPENAI_API_KEY (or ANTHROPIC_API_KEY) "

cat > "$REPORT" <<EOF
# Setup report

Generated: $(date -u '+%Y-%m-%dT%H:%M:%SZ')

## Components

| Check | Result |
| --- | --- |
| OpenBot (this repo) | $(git rev-parse --short HEAD 2>/dev/null || echo unknown) |
| OpenBot dependencies | $([ -d "$REPO_ROOT/node_modules" ] && echo installed || echo not installed) |
| OpenBot app (3010) | $RESULT_OPENBOT_APP |
| OpenBot server (3001) | $RESULT_OPENBOT_SERVER |
| OpenBot docker services | $RESULT_COMPOSE |
| hermes-agent clone | $(git -C "$REPO_ROOT/hermes-agent" rev-parse --short HEAD 2>/dev/null || echo missing) |
| hermes CLI | $HERMES_STATUS |
| supervisor | $SUPERVISOR_STATUS |
| hermes gateway (Telegram owner) | $HERMES_GATEWAY_STATUS |
| Telegram token | $TELEGRAM_TOKEN |
| Telegram connection mode | long polling, owned by the hermes-gateway service (OpenBot calls Hermes as its backend agent) |
| bun | $BUN_STATUS |
| docker | $DOCKER_STATUS |
| docker compose | $COMPOSE_STATUS |

## Missing secrets (names only, values are never printed)

${MISSING_SECRETS:-none detected in the environment}${MISSING_SECRETS:+
}
$([ -n "${HERMES_TELEGRAM_BOT_TOKEN:-}" ] || [ -f "$HOME/.hermes/.env" ] && grep -qE '^TELEGRAM_BOT_TOKEN=.' "$HOME/.hermes/.env" 2>/dev/null || echo "HERMES_TELEGRAM_BOT_TOKEN (add as a Codespace secret, then re-run: bash setup.sh)")

## Next manual steps

1. If model or Intelligence steps are pending, see STATUS.md.
2. Interactive CopilotKit sign-in (headless device flow, run at the repo root):
   npx --yes copilotkit@latest login --device
   npx --yes copilotkit@latest project select
   bun scripts/setup-learning.ts
3. Hermes provider: run hermes setup (or hermes setup --portal for Nous Portal OAuth) once.
EOF

echo "SETUP_REPORT.md written to $REPORT"
cat "$REPORT"
