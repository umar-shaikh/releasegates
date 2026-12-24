#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

require kubectl

mapfile -t nodes < <(kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}')
if (( ${#nodes[@]} == 0 )); then
  die "no Kubernetes nodes found"
fi

target="$(kubectl get nodes -l '!node-role.kubernetes.io/control-plane' -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)"
if [[ -z "$target" ]]; then
  target="${nodes[0]}"
fi

for node in "${nodes[@]}"; do
  kubectl label node "$node" releasegates.io/platform- >/dev/null 2>&1 || true
done
kubectl label node "$target" releasegates.io/platform=true --overwrite >/dev/null

log "Platform node selected: $target"
