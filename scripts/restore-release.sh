#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

service="${1:-}"
case "$service" in
  catalog|orders) ;;
  *) echo "Usage: $0 <catalog|orders>" >&2; exit 2 ;;
esac

require kubectl git python3

"$ROOT_DIR/scripts/set-image.sh" "$service" v1
wait_for_rollout "$service" 300
log "Restored $service to v1"
