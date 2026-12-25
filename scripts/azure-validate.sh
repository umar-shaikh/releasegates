#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

require kubectl curl python3

pf_pid=""
restore_needed=0

finish() {
  if [[ -n "$pf_pid" ]]; then
    kill "$pf_pid" >/dev/null 2>&1 || true
  fi
  if (( restore_needed == 1 )); then
    "$ROOT_DIR/scripts/set-image.sh" orders v1 >/dev/null 2>&1 || true
  fi
}
trap finish EXIT

for service in catalog orders; do
  wait_for_rollout "$service" 600
done

log "Starting ingress port-forward on 127.0.0.1:18080"
kubectl -n istio-system port-forward --address 127.0.0.1 svc/istio-ingressgateway 18080:80 \
  >/tmp/releasegates-azure-ingress.log 2>&1 &
pf_pid=$!

for _ in $(seq 1 30); do
  if curl -fsS --max-time 5 -H 'Host: catalog.releasegates.local' \
    http://127.0.0.1:18080/healthz >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

orders_json="$(curl -fsS --max-time 10 -H 'Host: orders.releasegates.local' \
  http://127.0.0.1:18080/api/orders)"
catalog_json="$(curl -fsS --max-time 10 -H 'Host: catalog.releasegates.local' \
  http://127.0.0.1:18080/api/catalog)"

python3 - "$orders_json" "$catalog_json" <<'PY'
import json
import sys

orders = json.loads(sys.argv[1])
catalog = json.loads(sys.argv[2])
assert orders["service"] == "orders", orders
assert orders["items"], orders
assert catalog["service"] == "catalog", catalog
assert len(catalog["items"]) >= 1, catalog
print("orders and catalog smoke test passed")
PY
log "Baseline smoke test passed"

restore_needed=1
"$ROOT_DIR/scripts/bad-release.sh" orders
"$ROOT_DIR/scripts/incident-report.sh" orders
"$ROOT_DIR/scripts/restore-release.sh" orders
restore_needed=0
log "Canary abort and rollback passed"

"$ROOT_DIR/scripts/node-fail.sh" drain
curl -fsS --max-time 10 -H 'Host: orders.releasegates.local' \
  http://127.0.0.1:18080/api/orders >/dev/null
"$ROOT_DIR/scripts/node-fail.sh" recover
log "Node drain and recovery passed"

log "Azure validation complete"
