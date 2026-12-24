#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

require az

failed=0
for group in "$AZURE_RESOURCE_GROUP" "$AZURE_NODE_RESOURCE_GROUP"; do
  exists="$(az group exists --name "$group")"
  if [[ "$exists" == "true" ]]; then
    printf 'Resource group still exists: %s\n' "$group" >&2
    failed=1
  else
    printf 'Resource group absent: %s\n' "$group"
  fi
done

mapfile -t mc_groups < <(az group list --query "[?starts_with(name, 'MC_${AZURE_RESOURCE_GROUP}')].name" -o tsv)
if (( ${#mc_groups[@]} > 0 )); then
  printf 'AKS-managed resource groups still exist: %s\n' "${mc_groups[*]}" >&2
  failed=1
fi

if [[ -f "$ROOT_DIR/infra/terraform.tfstate" ]]; then
  state_resources="$(terraform -chdir="$ROOT_DIR/infra" state list 2>/dev/null || true)"
  if [[ -n "$state_resources" ]]; then
    printf 'Terraform state still tracks resources:\n%s\n' "$state_resources" >&2
    failed=1
  else
    printf 'Terraform state is empty\n'
  fi
fi

if (( failed != 0 )); then
  exit 1
fi
printf 'Azure cleanup verified: no ReleaseGates resources remain.\n'
