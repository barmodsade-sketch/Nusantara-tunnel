#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUS_SCRIPT="${REPO_DIR:-${SCRIPT_DIR}/..}/plus/udp-custom.sh"
[[ ! -f "$PLUS_SCRIPT" ]] && PLUS_SCRIPT="/usr/local/lib/tunnel-plus/udp-custom.sh"

bash "$PLUS_SCRIPT" "${1:-install}"
