#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

service="${1:-}"
case "$service" in
  catalog|orders) ;;
  *) echo "Usage: $0 <catalog|orders>" >&2; exit 2 ;;
esac

require kubectl

"$ROOT_DIR/scripts/set-image.sh" "$service" v2

log "Waiting for Argo CD and Argo Rollouts to detect the bad $service canary"
deadline=$((SECONDS + 360))
last_phase=""
while (( SECONDS < deadline )); do
  read -r generation observed phase abort <<< "$(kubectl -n "$RELEASE_NAMESPACE" get rollout "$service" \
    -o jsonpath='{.metadata.generation} {.status.observedGeneration} {.status.phase} {.status.abort}' 2>/dev/null || true)"
  if [[ "$phase" != "$last_phase" ]]; then
    log "rollout/$service generation=${generation:-?} observed=${observed:-?} phase=${phase:-unknown} abort=${abort:-?}"
    last_phase="$phase"
  fi
  if [[ "$abort" == "true" || "$phase" == "Degraded" ]]; then
    log "Bad release aborted for $service"
    kubectl -n "$RELEASE_NAMESPACE" get analysisruns
    exit 0
  fi
  sleep 5
done

kubectl -n "$RELEASE_NAMESPACE" get rollout "$service" -o wide || true
kubectl -n "$RELEASE_NAMESPACE" get analysisruns || true
die "Timed out waiting for bad rollout to abort"
