#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

usage() {
  echo "Usage: $0 <catalog|orders> <v1|v2> [--no-push]" >&2
  exit 2
}

(( $# >= 2 )) || usage
service="$1"
tag="$2"
mode="${3:-}"

case "$service" in
  catalog|orders) ;;
  *) usage ;;
esac
case "$tag" in
  v1|v2) ;;
  *) usage ;;
esac

require git python3

file="$ROOT_DIR/gitops/$service/rollout.yaml"
image="${IMAGE_PREFIX}/releasegates-${service}:${tag}"

python3 - "$file" "$image" <<'PY'
import re
import sys

path, image = sys.argv[1], sys.argv[2]
with open(path, encoding="utf-8") as handle:
    text = handle.read()

pattern = re.compile(r"(?m)^(\s*image:\s*)\S+")
updated, count = pattern.subn(lambda match: match.group(1) + image, text, count=1)
if count != 1:
    raise SystemExit(f"expected exactly one image line in {path}, found {count}")

with open(path, "w", encoding="utf-8") as handle:
    handle.write(updated)
PY

git -C "$ROOT_DIR" add "$file"
if git -C "$ROOT_DIR" diff --cached --quiet; then
  log "Manifest already points $service at $tag"
else
  git -C "$ROOT_DIR" commit -m "release: ${service} ${tag}"
  log "Committed $service image change to $tag"
fi

if [[ "$mode" != "--no-push" ]]; then
  branch="$(git -C "$ROOT_DIR" branch --show-current)"
  [[ -n "$branch" ]] || die "detached HEAD; cannot push"
  git -C "$ROOT_DIR" push origin "$branch"
  log "Pushed $service image change to origin/$branch"

  if command -v kubectl >/dev/null 2>&1 && kubectl get namespace argocd >/dev/null 2>&1; then
    kubectl -n argocd annotate application "$service" argocd.argoproj.io/refresh=hard --overwrite >/dev/null 2>&1 || true
    log "Requested hard refresh of Argo CD application $service"
  fi
fi
