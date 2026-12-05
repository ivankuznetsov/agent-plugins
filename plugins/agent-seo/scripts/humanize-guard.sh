#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_ROOT="$(cd -P "${SCRIPT_DIR}/.." && pwd)"
GUARD_BIN="${PLUGIN_ROOT}/data_sources/ruby/bin/seo-humanize-guard"

if ! command -v ruby >/dev/null 2>&1; then
  echo "[agent-seo] Ruby 3.0+ not found. Install Ruby 3.0+ to run humanize-guard." >&2
  exit 1
fi

if ! ruby -e 'exit(RUBY_VERSION.split(".").first.to_i >= 3 ? 0 : 1)'; then
  echo "[agent-seo] Ruby 3.0+ required to run humanize-guard (found $(ruby -e 'print RUBY_VERSION'))." >&2
  exit 1
fi

if [ ! -f "$GUARD_BIN" ]; then
  echo "[agent-seo] Guard executable not found at ${GUARD_BIN}." >&2
  exit 1
fi

exec ruby "$GUARD_BIN" "$@"
