#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

require docker kind
kind get clusters | grep -qx "$KIND_CLUSTER_NAME" || die "Kind cluster $KIND_CLUSTER_NAME does not exist"

for service in catalog orders; do
  v1="${IMAGE_PREFIX}/releasegates-${service}:v1"
  v2="${IMAGE_PREFIX}/releasegates-${service}:v2"
  log "Building $v1"
  DOCKER_BUILDKIT=1 docker build \
    --network host \
    --build-arg DEFAULT_FAULT_RATE=0.0 \
    --build-arg SERVICE_VERSION=v1 \
    -t "$v1" \
    "$ROOT_DIR/app/$service"
  log "Building $v2"
  DOCKER_BUILDKIT=1 docker build \
    --network host \
    --build-arg DEFAULT_FAULT_RATE=1.0 \
    --build-arg SERVICE_VERSION=v2 \
    -t "$v2" \
    "$ROOT_DIR/app/$service"
  log "Loading $service images into Kind cluster $KIND_CLUSTER_NAME"
  kind load docker-image "$v1" "$v2" --name "$KIND_CLUSTER_NAME"
done
