#!/usr/bin/env bash
# Entry point the Codespace runs automatically on creation (postCreateCommand).
# All real work lives in ../setup.sh at the repository root.
set -u
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec bash "$REPO_ROOT/setup.sh"
