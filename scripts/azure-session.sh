#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

usage() {
  cat >&2 <<EOF
Usage:
  ALLOW_AZURE=1 $0 start
  $0 cleanup
EOF
  exit 2
}

cleanup_azure() {
  local rc="${1:-0}"
  trap - EXIT INT TERM
  set +e

  log "Cleaning up Azure resources"
  if [[ -d "$ROOT_DIR/infra/.terraform" ]]; then
    terraform -chdir="$ROOT_DIR/infra" destroy -auto-approve -input=false || true
  fi

  local group
  for group in "$AZURE_RESOURCE_GROUP" "$AZURE_NODE_RESOURCE_GROUP"; do
    if [[ "$(az group exists --name "$group")" == "true" ]]; then
      log "Deleting resource group $group"
      az group delete --name "$group" --yes --no-wait || true
    fi
  done

  local deadline=$((SECONDS + 900))
  while (( SECONDS < deadline )); do
    local remaining=0
    for group in "$AZURE_RESOURCE_GROUP" "$AZURE_NODE_RESOURCE_GROUP"; do
      if [[ "$(az group exists --name "$group")" == "true" ]]; then
        remaining=1
      fi
    done
    if (( remaining == 0 )); then
      break
    fi
    sleep 10
  done

  "$ROOT_DIR/scripts/verify-cleanup.sh"
  local cleanup_rc=$?
  if (( rc == 0 && cleanup_rc != 0 )); then
    rc=1
  fi
  if (( cleanup_rc != 0 )); then
    log "Cleanup verification failed; inspect Azure resource groups manually"
  else
    log "Azure cleanup complete"
  fi
  exit "$rc"
}

command="${1:-start}"

if [[ "$command" == "cleanup" ]]; then
  require az terraform
  cleanup_azure 0
fi

if [[ "$command" != "start" ]]; then
  usage
fi

if [[ "${ALLOW_AZURE:-}" != "1" ]]; then
  die "Azure provisioning is disabled. Set ALLOW_AZURE=1 to create an ephemeral session."
fi

require az terraform kubectl helm git docker

if [[ "${AZURE_NON_INTERACTIVE:-}" != "1" && -z "${AZURE_HOLD_SECONDS:-}" ]]; then
  [[ -t 0 ]] || die "interactive terminal required unless AZURE_NON_INTERACTIVE=1 or AZURE_HOLD_SECONDS is set"
fi

az account show --query '{name:name, id:id}' -o table >/dev/null
log "Azure subscription: $(az account show --query name -o tsv)"

if [[ "$(az group exists --name "$AZURE_RESOURCE_GROUP")" == "true" ]]; then
  die "resource group $AZURE_RESOURCE_GROUP already exists; run '$0 cleanup' first"
fi
if [[ "$(az group exists --name "$AZURE_NODE_RESOURCE_GROUP")" == "true" ]]; then
  die "resource group $AZURE_NODE_RESOURCE_GROUP already exists; run '$0 cleanup' first"
fi

terraform -chdir="$ROOT_DIR/infra" init -input=false
if [[ -n "$(terraform -chdir="$ROOT_DIR/infra" state list 2>/dev/null || true)" ]]; then
  die "Terraform state is not empty; run '$0 cleanup' first"
fi

for service in catalog orders; do
  for tag in v1 v2; do
    image="${IMAGE_PREFIX}/releasegates-${service}:${tag}"
    if ! docker manifest inspect "$image" >/dev/null 2>&1; then
      die "image not available in registry: $image (publish images first)"
    fi
  done
done

trap 'cleanup_azure $?' EXIT INT TERM

log "Provisioning ephemeral AKS cluster in $AZURE_RESOURCE_GROUP"
terraform -chdir="$ROOT_DIR/infra" apply -auto-approve -input=false

aks_cluster_name="$(terraform -chdir="$ROOT_DIR/infra" output -raw aks_cluster_name)"
az aks get-credentials \
  --resource-group "$AZURE_RESOURCE_GROUP" \
  --name "$aks_cluster_name" \
  --overwrite-existing >/dev/null

kubectl wait --for=condition=Ready nodes --all --timeout=600s

"$ROOT_DIR/scripts/label-platform-node.sh"
"$ROOT_DIR/scripts/install-platform.sh"

log "Registering Argo CD applications"
kubectl apply -f "$ROOT_DIR/gitops/argocd/apps.yaml"
for service in catalog orders; do
  wait_for_rollout "$service" 600
done

log "Azure ReleaseGates session is ready"
"$ROOT_DIR/scripts/access.sh"

if [[ "${AZURE_NON_INTERACTIVE:-}" == "1" ]]; then
  log "Running automated Azure validation"
  "$ROOT_DIR/scripts/azure-validate.sh"
elif [[ -n "${AZURE_HOLD_SECONDS:-}" ]]; then
  log "Holding Azure session for ${AZURE_HOLD_SECONDS}s (Ctrl-C triggers cleanup)"
  sleep "$AZURE_HOLD_SECONDS"
else
  printf '\nPress Enter to destroy the ephemeral Azure session, or Ctrl-C to trigger cleanup.\n'
  read -r _ || true
fi

cleanup_azure 0
