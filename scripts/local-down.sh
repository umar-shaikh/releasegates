#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

require kind

log "Deleting Kind cluster $KIND_CLUSTER_NAME"
kind delete cluster --name "$KIND_CLUSTER_NAME"
log "Kind cluster deleted"
