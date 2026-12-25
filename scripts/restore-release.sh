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

for _ in $(seq 1 12); do
  if [[ "$(kubectl -n "$RELEASE_NAMESPACE" get rollout "$service" -o jsonpath='{.status.abort}' 2>/dev/null || true)" != "true" ]]; then
    break
  fi
  sleep 5
done

if [[ "$(kubectl -n "$RELEASE_NAMESPACE" get rollout "$service" -o jsonpath='{.status.abort}' 2>/dev/null || true)" == "true" ]]; then
  kubectl -n "$RELEASE_NAMESPACE" patch rollout "$service" \
    --subresource=status --type=merge -p '{"status":{"abort":false}}' >/dev/null
fi

wait_for_rollout "$service" 300
log "Restored $service to v1"
