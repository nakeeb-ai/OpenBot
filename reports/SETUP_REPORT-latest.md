# Setup report

Generated: 2026-12-08T23:31:19Z

## Components

| Check | Result |
| --- | --- |
| OpenBot (this repo) | 8ac8c02 |
| OpenBot dependencies | installed |
| OpenBot app (3010) | not running |
| OpenBot server (3001) | not running |
| Hermes AG-UI adapter (8765) | not running |
| OpenBot docker services | unknown |
| hermes-agent clone | d5ffc337 |
| hermes CLI | Hermes Agent v1.0.0 (2026.9.24) · stable · local 2e0157dd9307 |
| hermes doctor | WARN/FAIL (run 'hermes doctor' for details) |
| bun | 1.4.5 |
| docker | Docker version 29.4.2, build 055a478 |
| docker compose | 5.1.3 |

## Missing secrets (names only, values are never printed)

OPENAI_API_KEY (or ANTHROPIC_API_KEY + BOT_PROVIDER=anthropic), CPK_INTELLIGENCE_API_KEY, HF_TOKEN, MISTRAL_API_KEY

## Next manual steps

1. Add any missing Codespace secrets listed above, then re-run: `bash setup.sh`
2. If `CPK_INTELLIGENCE_API_KEY` is not set as a secret, run the interactive CopilotKit device flow at the repo root:
   ```bash
   npx --yes copilotkit@latest login --device
   npx --yes copilotkit@latest project select
   bun scripts/setup-learning.ts
   ```
3. Start OpenBot + Hermes AG-UI adapter: `bash scripts/start-openbot.sh`
4. Verify: `bash scripts/health-check.sh`
