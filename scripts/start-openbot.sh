#!/usr/bin/env bash
# Start OpenBot in the background inside the Codespace.
# Usage: bash scripts/start-openbot.sh
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$HOME/.bun/bin:$HOME/.local/bin:$HOME/.hermes/bin:$HOME/bin:$PATH"

cd "$REPO_ROOT"

if curl -sf -o /dev/null --max-time 3 http://localhost:3010 2>/dev/null; then
  echo "OpenBot app is already answering on port 3010."
  exit 0
fi

nohup bash scripts/start.sh > "$REPO_ROOT/openbot-start.log" 2>&1 < /dev/null &
echo $! > "$REPO_ROOT/openbot.pid"
echo "OpenBot start.sh launched in background (PID $(cat "$REPO_ROOT/openbot.pid"))."
echo "Logs: openbot-start.log   App: http://localhost:3010   API: http://localhost:3001"
