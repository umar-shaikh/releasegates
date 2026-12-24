#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

service="${1:-}"
case "$service" in
  ""|catalog|orders) ;;
  *) echo "Usage: $0 [catalog|orders]" >&2; exit 2 ;;
esac

require kubectl

mkdir -p "$ROOT_DIR/artifacts"
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
file="$ROOT_DIR/artifacts/incident-${stamp}.md"

{
  echo "# ReleaseGates incident report"
  echo
  echo "- Generated: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "- Kubernetes context: $(kubectl config current-context 2>/dev/null || true)"
  echo "- Namespace: $RELEASE_NAMESPACE"
  echo
  echo "## Rollouts"
  kubectl -n "$RELEASE_NAMESPACE" get rollouts -o wide 2>&1 || true
  echo
  echo "## AnalysisRuns"
  kubectl -n "$RELEASE_NAMESPACE" get analysisruns 2>&1 || true
  echo
  echo "## Pods"
  kubectl -n "$RELEASE_NAMESPACE" get pods -o wide 2>&1 || true
  echo
  echo "## Services"
  kubectl -n "$RELEASE_NAMESPACE" get services 2>&1 || true
  echo
  echo "## Argo CD applications"
  kubectl -n argocd get applications 2>&1 || true
  echo
  echo "## Recent events"
  kubectl -n "$RELEASE_NAMESPACE" get events --sort-by=.lastTimestamp 2>&1 | tail -n 60 || true
  if [[ -n "$service" ]]; then
    echo
    echo "## Rollout detail: $service"
    kubectl -n "$RELEASE_NAMESPACE" describe rollout "$service" 2>&1 || true
  fi
} >"$file"

log "Incident report written to $file"
