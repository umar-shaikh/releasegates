#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

cat <<EOF
Port-forward commands:
  kubectl -n istio-system port-forward svc/istio-ingressgateway 8080:80
  kubectl -n argocd port-forward svc/argocd-server 8081:80
  kubectl -n observability port-forward svc/kube-prometheus-stack-grafana 3000:80
  kubectl -n observability port-forward svc/kube-prometheus-stack-prometheus 9090:9090
  kubectl -n istio-system port-forward svc/kiali 20001:20001
  kubectl -n argo-rollouts port-forward svc/argo-rollouts-dashboard 3100:3100

App calls after ingress port-forward:
  curl -s -H 'Host: orders.releasegates.local' http://localhost:8080/api/orders
  curl -s -H 'Host: catalog.releasegates.local' http://localhost:8080/api/catalog

Argo CD admin password:
  kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d

Grafana admin password:
  kubectl -n observability get secret kube-prometheus-stack-grafana -o jsonpath='{.data.admin-password}' | base64 -d
EOF
