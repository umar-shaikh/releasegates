# Runbook

## Azure validation

```bash
ALLOW_AZURE=1 AZURE_NON_INTERACTIVE=1 scripts/azure-session.sh start
```

This provisions the ephemeral AKS session, runs `scripts/azure-validate.sh`, and destroys all resources. The validation checks:

1. Both Rollouts reach `Healthy`.
2. `orders` and `catalog` return 200 through the ingress gateway.
3. `scripts/bad-release.sh orders` aborts the canary and keeps `v1` serving.
4. `scripts/incident-report.sh orders` writes a complete report under `artifacts/`.
5. `scripts/restore-release.sh orders` restores the service to `v1`.
6. `scripts/node-fail.sh drain` keeps both services available, then `scripts/node-fail.sh recover` uncordons the node.

The local Kind scripts remain optional and are not part of the Azure validation path.

## Useful checks

```bash
kubectl -n releasegates get rollouts,analysisruns,pods,svc -o wide
kubectl -n argocd get applications
kubectl -n releasegates get virtualservice catalog-vs orders-vs -o yaml
kubectl -n releasegates get peerauthentication default -o yaml
```

## Bad release and rollback

```bash
scripts/bad-release.sh orders
scripts/incident-report.sh orders
scripts/restore-release.sh orders
```

`bad-release.sh` commits and pushes the `v2` image change. Argo CD syncs it, Argo Rollouts starts the canary, and the AnalysisRun aborts on error rate.

## Node drain

```bash
scripts/node-fail.sh drain
scripts/node-fail.sh recover
```

## Azure session

```bash
ALLOW_AZURE=1 scripts/azure-session.sh start
```

Press Enter to clean up. Use `Ctrl-C` to trigger the same cleanup path. In non-interactive mode the validation runs automatically before cleanup. After any manual failure, run:

```bash
scripts/azure-session.sh cleanup
scripts/verify-cleanup.sh
```

## Troubleshooting

- If Rollouts do not sync, confirm the GitHub repository is public and `main` contains `gitops/`.
- If pods are `ImagePullBackOff` on Azure, confirm the GHCR packages are public.
- If Kiali has no graph, confirm the `istio-proxy` scrape job exists in Prometheus and the ingress gateway is receiving load.
- If `scripts/set-image.sh` cannot push, confirm `origin` points to the GitHub repository and credentials are available.
