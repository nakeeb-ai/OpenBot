#!/usr/bin/env python3
"""
Register the Hermes Space AG-UI Adapter as an OpenBot external Bot.
Verifies both OpenBot server (:3001) and Hermes AG-UI adapter (:8765) are healthy,
then prints or posts the AG-UI Bot registration payload.
"""

from __future__ import annotations

import json
import os
import sys
import httpx

OPENBOT_SERVER = os.environ.get("OPENBOT_SERVER_URL", "http://127.0.0.1:3001").rstrip("/")
ADAPTER_HEALTH = os.environ.get("HERMES_ADAPTER_HEALTH_URL", "http://127.0.0.1:8765/health")
ADAPTER_AGUI_ENDPOINT = os.environ.get("HERMES_ADAPTER_AGUI_URL", "http://hermes-agui-adapter:8765/agui")


def main() -> int:
    print(f"Checking Hermes AG-UI Adapter at {ADAPTER_HEALTH} ...")
    try:
        r = httpx.get(ADAPTER_HEALTH, timeout=10.0)
        r.raise_for_status()
        print("  Adapter OK:", json.dumps(r.json()))
    except Exception as exc:
        print(f"  ERROR: Hermes AG-UI Adapter unreachable: {exc}", file=sys.stderr)
        return 1

    print(f"Checking OpenBot server at {OPENBOT_SERVER} ...")
    try:
        r = httpx.get(f"{OPENBOT_SERVER}/", timeout=10.0)
        print(f"  OpenBot server responded: HTTP {r.status_code}")
    except Exception as exc:
        print(f"  WARN: OpenBot server not running yet ({exc}).")
        print("  Once OpenBot is up (bash scripts/start-openbot.sh), register this Bot in OpenBot UI:")
        print(f"    Name:     Hermes Space Builder")
        print(f"    Protocol: AG-UI")
        print(f"    Endpoint: {ADAPTER_AGUI_ENDPOINT}")
        print(f"    Allowed:  AGENT_ENDPOINT_ALLOWED_HOSTS=hermes-agui-adapter:8765,localhost:8765,127.0.0.1:8765")
        return 0

    print("\nReady to register in OpenBot UI -> Bots -> Add Bot (Bring Your Own Agent / AG-UI):")
    print(f"  Endpoint URL: {ADAPTER_AGUI_ENDPOINT}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
