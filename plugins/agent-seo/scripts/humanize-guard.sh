#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="${CLAUDE_PLUGIN_ROOT:-$(cd "${SCRIPT_DIR}/.." && pwd)}"
GUARD_BIN="${PLUGIN_ROOT}/data_sources/ruby/bin/seo-humanize-guard"

if ! command -v ruby >/dev/null 2>&1; then
  echo "[agent-seo] Ruby not found. Install Ruby 3.0+ to run humanize-guard." >&2
  exit 1
fi

exec ruby "$GUARD_BIN" "$@"
