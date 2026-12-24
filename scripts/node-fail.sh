#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

require kubectl

mode="${1:-drain}"
case "$mode" in
  drain|recover) ;;
  *) echo "Usage: $0 [drain|recover]" >&2; exit 2 ;;
esac

node="$(kubectl get nodes -l '!releasegates.io/platform' -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)"
if [[ -z "$node" ]]; then
  node="$(kubectl get nodes -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)"
fi
[[ -n "$node" ]] || die "no Kubernetes node found"

if [[ "$mode" == "recover" ]]; then
  kubectl uncordon "$node"
  for service in catalog orders; do
    wait_for_rollout "$service" 300
  done
  log "Node $node uncordoned"
  exit 0
fi

log "Cordoning and draining application pods from $node"
kubectl cordon "$node"
kubectl drain "$node" \
  --ignore-daemonsets \
  --delete-emptydir-data \
  --pod-selector='app in (orders,catalog)' \
  --timeout=180s

for service in catalog orders; do
  wait_for_rollout "$service" 300
done

kubectl -n "$RELEASE_NAMESPACE" get pods -o wide
log "Node drain complete. Run $0 recover to uncordon $node"
