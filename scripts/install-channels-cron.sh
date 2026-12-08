#!/usr/bin/env bash
# Install an idempotent daily cron job (09:00 UTC) for the faceless channels pipeline inside the Codespace.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CRON_LINE="0 9 * * * cd ${REPO_ROOT} && python3 pipelines/faceless-channels/run_channel.py --dry-run >> ${REPO_ROOT}/reports/cron-channels.log 2>&1"

(crontab -l 2>/dev/null | grep -v "pipelines/faceless-channels/run_channel.py"; echo "$CRON_LINE") | crontab -
echo "Installed daily cron job (09:00 UTC):"
echo "  $CRON_LINE"
