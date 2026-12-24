#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ROOT_DIR
export GITHUB_OWNER="${GITHUB_OWNER:-umar-shaikh}"
export GITHUB_REPO="${GITHUB_REPO:-releasegates}"
export GITHUB_BRANCH="${GITHUB_BRANCH:-main}"
export IMAGE_PREFIX="${IMAGE_PREFIX:-ghcr.io/${GITHUB_OWNER}}"
export RELEASE_NAMESPACE="${RELEASE_NAMESPACE:-releasegates}"
export KIND_CLUSTER_NAME="${KIND_CLUSTER_NAME:-releasegates-local}"
export AZURE_RESOURCE_GROUP="${AZURE_RESOURCE_GROUP:-rg-releasegates-demo}"
export AZURE_NODE_RESOURCE_GROUP="${AZURE_NODE_RESOURCE_GROUP:-rg-releasegates-demo-nodes}"

log() {
  printf '\n[%s] %s\n' "$(date +%H:%M:%S)" "$*"
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

require() {
  local cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || die "missing required command: $cmd"
  done
}

rollout_phase() {
  local name="$1"
  kubectl -n "$RELEASE_NAMESPACE" get rollout "$name" -o jsonpath='{.status.phase}' 2>/dev/null || true
}

wait_for_rollout() {
  local name="$1"
  local timeout_seconds="${2:-300}"
  local elapsed=0
  local phase=""
  while (( elapsed < timeout_seconds )); do
    phase="$(rollout_phase "$name")"
    if [[ "$phase" == "Healthy" ]]; then
      log "rollout/$name is Healthy"
      return 0
    fi
    sleep 5
    elapsed=$((elapsed + 5))
  done
  printf 'Timed out waiting for rollout/%s (phase=%s)\n' "$name" "${phase:-unknown}" >&2
  return 1
}
