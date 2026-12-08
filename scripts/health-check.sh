#!/usr/bin/env bash
# Health checks for the OpenBot + Hermes Codespace, and SETUP_REPORT.md writer.
# Safe to run any time: bash scripts/health-check.sh
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPORT="$REPO_ROOT/SETUP_REPORT.md"
export PATH="$HOME/.bun/bin:$HOME/.local/bin:$HOME/.hermes/bin:$HOME/bin:$PATH"

# Load .env safely (without printing values) so missing-secret checks reflect .env too
if [ -f "$REPO_ROOT/.env" ]; then
  set -a
  # shellcheck disable=SC1091
  source "$REPO_ROOT/.env" 2>/dev/null || true
  set +a
fi

RESULT_OPENBOT_APP="not running"
RESULT_OPENBOT_SERVER="not running"
RESULT_HERMES_ADAPTER="not running"
RESULT_COMPOSE="unknown"

if command -v curl >/dev/null 2>&1; then
  code_app="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://localhost:3010 2>/dev/null || true)"
  code_app="${code_app:-000}"
  [ "$code_app" != "000" ] && RESULT_OPENBOT_APP="HTTP $code_app on :3010"

  code_srv="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://localhost:3001/ 2>/dev/null || true)"
  code_srv="${code_srv:-000}"
  [ "$code_srv" != "000" ] && RESULT_OPENBOT_SERVER="HTTP $code_srv on :3001"

  code_adp="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://localhost:8765/health 2>/dev/null || true)"
  code_adp="${code_adp:-000}"
  [ "$code_adp" != "000" ] && RESULT_HERMES_ADAPTER="HTTP $code_adp on :8765"
fi

if command -v docker >/dev/null 2>&1 && docker compose ps >/dev/null 2>&1; then
  RESULT_COMPOSE="$(docker compose ps --format '{{.Service}}: {{.State}}' 2>/dev/null | tr '\n' '; ' || echo unknown)"
  if [ "$RESULT_OPENBOT_SERVER" = "not running" ]; then
    mkdir -p "$REPO_ROOT/reports"
    docker compose logs --tail=50 server > "$REPO_ROOT/reports/server-logs-latest.txt" 2>&1 || true
  fi
fi

HERMES_STATUS="not found"
HERMES_DOCTOR="not run"
if command -v hermes >/dev/null 2>&1; then
  HERMES_STATUS="$(timeout 60 hermes --version 2>&1 | head -n1 || echo 'installed, version check failed')"
  if timeout 60 hermes doctor >/dev/null 2>&1; then
    HERMES_DOCTOR="PASS"
  else
    HERMES_DOCTOR="WARN/FAIL (run 'hermes doctor' for details)"
  fi
fi

BUN_STATUS="$(command -v bun >/dev/null 2>&1 && bun --version || echo 'not found')"
DOCKER_STATUS="$(command -v docker >/dev/null 2>&1 && docker --version || echo 'not found')"
COMPOSE_STATUS="$(docker compose version --short 2>/dev/null || echo 'not found')"

MISSING_SECRETS=""
[ -n "${OPENAI_API_KEY:-}" ] || [ -n "${ANTHROPIC_API_KEY:-}" ] || MISSING_SECRETS="${MISSING_SECRETS}OPENAI_API_KEY (or ANTHROPIC_API_KEY + BOT_PROVIDER=anthropic), "
[ -n "${CPK_INTELLIGENCE_API_KEY:-}" ] || [ -n "${INTELLIGENCE_API_KEY:-}" ] || MISSING_SECRETS="${MISSING_SECRETS}CPK_INTELLIGENCE_API_KEY, "
[ -n "${HF_TOKEN:-}" ] || MISSING_SECRETS="${MISSING_SECRETS}HF_TOKEN, "
[ -n "${MISTRAL_API_KEY:-}" ] || MISSING_SECRETS="${MISSING_SECRETS}MISTRAL_API_KEY, "
[ -n "${HERMES_SPACE_URL:-}" ] || MISSING_SECRETS="${MISSING_SECRETS}HERMES_SPACE_URL, "
MISSING_SECRETS="${MISSING_SECRETS%, }"

cat > "$REPORT" <<EOF
# Setup report

Generated: $(date -u '+%Y-%m-%dT%H:%M:%SZ')

## Components

| Check | Result |
| --- | --- |
| OpenBot (this repo) | $(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown) |
| OpenBot dependencies | $([ -d "$REPO_ROOT/node_modules" ] && echo installed || echo not installed) |
| OpenBot app (3010) | $RESULT_OPENBOT_APP |
| OpenBot server (3001) | $RESULT_OPENBOT_SERVER |
| Hermes AG-UI adapter (8765) | $RESULT_HERMES_ADAPTER |
| OpenBot docker services | $RESULT_COMPOSE |
| hermes-agent clone | $(git -C "$REPO_ROOT/hermes-agent" rev-parse --short HEAD 2>/dev/null || echo missing) |
| hermes CLI | $HERMES_STATUS |
| hermes doctor | $HERMES_DOCTOR |
| bun | $BUN_STATUS |
| docker | $DOCKER_STATUS |
| docker compose | $COMPOSE_STATUS |

## Missing secrets (names only, values are never printed)

${MISSING_SECRETS:-none detected in the environment or .env}

## Next manual steps

1. Add any missing Codespace secrets listed above, then re-run: \`bash setup.sh\`
2. If \`CPK_INTELLIGENCE_API_KEY\` is not set as a secret, run the interactive CopilotKit device flow at the repo root:
   \`\`\`bash
   npx --yes copilotkit@latest login --device
   npx --yes copilotkit@latest project select
   bun scripts/setup-learning.ts
   \`\`\`
3. Start OpenBot + Hermes AG-UI adapter: \`bash scripts/start-openbot.sh\`
4. Verify: \`bash scripts/health-check.sh\`
EOF

echo "SETUP_REPORT.md written to $REPORT"
cat "$REPORT"
