#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

require kind kubectl helm docker

if ! kind get clusters | grep -qx "$KIND_CLUSTER_NAME"; then
  log "Creating Kind cluster $KIND_CLUSTER_NAME"
  kind create cluster --name "$KIND_CLUSTER_NAME" --config "$ROOT_DIR/local/kind-config.yaml"
else
  log "Kind cluster $KIND_CLUSTER_NAME already exists"
fi

kubectl config use-context "kind-${KIND_CLUSTER_NAME}" >/dev/null
kubectl wait --for=condition=Ready nodes --all --timeout=600s

"$ROOT_DIR/scripts/build-local-images.sh"
"$ROOT_DIR/scripts/install-platform.sh"

log "Registering Argo CD applications"
kubectl apply -f "$ROOT_DIR/gitops/argocd/apps.yaml"
for service in catalog orders; do
  wait_for_rollout "$service" 600
done

log "Local ReleaseGates is ready"
"$ROOT_DIR/scripts/access.sh"
