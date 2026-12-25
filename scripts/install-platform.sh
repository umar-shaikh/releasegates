#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

require helm kubectl

log "Updating Helm repositories"
helm repo add --force-update argo https://argoproj.github.io/argo-helm >/dev/null
helm repo add --force-update prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null
helm repo add --force-update kiali https://kiali.org/helm-charts >/dev/null
helm repo add --force-update istio https://blob.istio.io/istio-release/charts >/dev/null
helm repo update >/dev/null

"$ROOT_DIR/scripts/label-platform-node.sh"

helm_retry() {
  local attempt
  for attempt in 1 2 3; do
    if "$@"; then
      return 0
    fi
    log "Helm command failed (attempt $attempt/3); retrying in 10s"
    sleep 10
  done
  return 1
}

log "Installing Istio"
helm_retry helm upgrade --install istio-base istio/base \
  -n istio-system --create-namespace \
  --wait --timeout 5m
helm_retry helm upgrade --install istiod istio/istiod \
  -n istio-system \
  -f "$ROOT_DIR/gitops/values/istio-istiod.yaml" \
  --wait --timeout 5m
helm_retry helm upgrade --install istio-ingressgateway istio/gateway \
  -n istio-system \
  -f "$ROOT_DIR/gitops/values/istio-gateway.yaml" \
  --wait --timeout 5m

log "Installing Prometheus and Grafana"
KUBE_PROMETHEUS_VERSION="${KUBE_PROMETHEUS_CHART_VERSION:-96.10.0}"
KUBE_PROMETHEUS_CHART="/tmp/releasegates-kube-prometheus-stack-${KUBE_PROMETHEUS_VERSION}.tgz"
if [[ ! -s "$KUBE_PROMETHEUS_CHART" ]]; then
  curl -fL --retry 5 --retry-delay 5 --connect-timeout 20 --max-time 300 \
    -o "$KUBE_PROMETHEUS_CHART" \
    "https://github.com/prometheus-community/helm-charts/releases/download/kube-prometheus-stack-${KUBE_PROMETHEUS_VERSION}/kube-prometheus-stack-${KUBE_PROMETHEUS_VERSION}.tgz" \
    || { rm -f "$KUBE_PROMETHEUS_CHART"; KUBE_PROMETHEUS_CHART="prometheus-community/kube-prometheus-stack"; }
fi
helm_retry helm upgrade --install kube-prometheus-stack "$KUBE_PROMETHEUS_CHART" \
  -n observability --create-namespace \
  -f "$ROOT_DIR/gitops/values/kube-prometheus-stack.yaml" \
  --wait --timeout 10m

log "Installing Kiali"
helm_retry helm upgrade --install kiali-server kiali/kiali-server \
  -n istio-system \
  -f "$ROOT_DIR/gitops/values/kiali.yaml" \
  --wait --timeout 5m

log "Installing Argo CD"
helm_retry helm upgrade --install argocd argo/argo-cd \
  -n argocd --create-namespace \
  -f "$ROOT_DIR/gitops/values/argo-cd.yaml" \
  --wait --timeout 10m

log "Installing Argo Rollouts"
helm_retry helm upgrade --install argo-rollouts argo/argo-rollouts \
  -n argo-rollouts --create-namespace \
  -f "$ROOT_DIR/gitops/values/argo-rollouts.yaml" \
  --wait --timeout 10m

log "Waiting for required CRDs"
kubectl wait --for=condition=Established crd/gateways.networking.istio.io --timeout=120s
kubectl wait --for=condition=Established crd/virtualservices.networking.istio.io --timeout=120s
kubectl wait --for=condition=Established crd/peerauthentications.security.istio.io --timeout=120s
kubectl wait --for=condition=Established crd/servicemonitors.monitoring.coreos.com --timeout=120s
kubectl wait --for=condition=Established crd/rollouts.argoproj.io --timeout=120s
kubectl wait --for=condition=Established crd/analysistemplates.argoproj.io --timeout=120s

log "Applying ReleaseGates platform resources"
kubectl apply -k "$ROOT_DIR/gitops/platform"
kubectl apply -f "$ROOT_DIR/gitops/observability/grafana-dashboard.yaml"

log "Platform installation complete"
