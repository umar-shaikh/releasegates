# ReleaseGates

ReleaseGates is an ephemeral Azure progressive-delivery lab built to demonstrate practical Kubernetes and Azure DevOps skills without leaving expensive cloud resources running.

It runs a small `orders` -> `catalog` FastAPI application through an Istio service mesh, deploys it with Argo CD, releases it with Argo Rollouts canaries, observes it with Prometheus/Grafana/Kiali, and packages a reproducible ephemeral Azure AKS session that cleans itself up.

## What it demonstrates

- GitOps with Argo CD and automated sync/self-heal
- Progressive delivery with Argo Rollouts and Istio VirtualService traffic splitting
- Automated canary analysis against Prometheus SLOs
- Service-to-service mTLS with Istio `PeerAuthentication`
- Service mesh visibility with Kiali and Grafana
- Minimal two-node AKS sizing with Terraform
- Node-drain fault tolerance with PDBs and topology-aware scheduling
- Safe ephemeral cloud usage with an explicit Azure guard and self-cleaning cleanup trap

## Architecture

![ReleaseGates architecture](docs/images/architecture.png)

| Component | Role |
| --- | --- |
| `catalog` | FastAPI service returning catalog items; exposes `/metrics` |
| `orders` | FastAPI service calling `catalog`; exposes `/metrics` |
| Istio | Sidecar mesh, ingress gateway, mTLS, VirtualService canary routing |
| Argo Rollouts | Canary steps, Prometheus AnalysisTemplates, automatic abort |
| Argo CD | GitOps sync of `gitops/catalog` and `gitops/orders` |
| kube-prometheus-stack | Prometheus, Grafana, Istio-backed SLO dashboard, alerting rules |
| Kiali | Service graph and Istio configuration visibility |
| Terraform | AKS Free tier, two small nodes in `eastus`, deterministic resource groups |
| Kind | Optional local lab only; Azure is the validation path |

Traffic path:

```text
loadgen -> Istio ingressgateway -> VirtualService -> stable/canary Services
                                              \
                                               -> orders pods -> catalog pods
```

The `catalog` and `orders` Rollouts each use:

- `replicas: 2`
- canary weights `20 -> 50 -> 100`
- 45 second pauses at 20% and 50%
- `releasegates-slo` analysis: abort when 5xx ratio exceeds 5%, traffic drops to zero, or p95 latency exceeds 500 ms
- `PodDisruptionBudget` `minAvailable: 1`
- pod security context with non-root, read-only root filesystem, dropped capabilities
- soft hostname topology spreading

Images are tagged `v1` and `v2`. `v1` is healthy. `v2` is intentionally built with `DEFAULT_FAULT_RATE=1.0` so every canary release fails reliably for the rollback demo.

## Live Azure screenshots

These screenshots were captured from an ephemeral Azure AKS session of this repo (healthy `orders:v1` and `catalog:v1` rollout).

| Argo CD applications | Grafana SLO dashboard |
| --- | --- |
| ![Argo CD applications](docs/images/argocd-applications.png) | ![Grafana SLO dashboard](docs/images/grafana-slo.png) |

![Kiali versioned app graph](docs/images/kiali-topology.png)

The Grafana panels come from Istio destination telemetry, so the same metrics drive the dashboard and the Rollout analysis. The Kiali graph shows ingress to `orders` and `catalog` with 100% success and 0% errors during the healthy baseline.

## Optional local lab

Prerequisites: `docker`, `kind`, `kubectl`, `helm`, `git`, and `python3`.

```bash
kind create cluster --name releasegates-local --config local/kind-config.yaml
scripts/local-up.sh
```

`local-up.sh`:

1. Creates or reuses the Kind cluster.
2. Labels one worker as `releasegates.io/platform=true` for platform components.
3. Builds and loads `v1` and `v2` images into Kind.
4. Installs Istio, Kiali, kube-prometheus-stack, Argo CD, and Argo Rollouts.
5. Applies the ReleaseGates platform resources.
6. Registers the Argo CD applications and waits for both Rollouts to become Healthy.

Port-forward and credential commands:

```bash
scripts/access.sh
```

The local cluster stays running until you remove it:

```bash
scripts/local-down.sh
```

## Demo runbook

### 1. Bad release and automatic rollback

```bash
scripts/bad-release.sh orders
scripts/incident-report.sh orders
scripts/restore-release.sh orders
```

What to show:

- Argo CD syncs the committed image change.
- Argo Rollouts moves `orders` to a 20% canary.
- The AnalysisRun sees the injected 503s and aborts the rollout.
- The stable `v1` ReplicaSet keeps serving production traffic.
- The incident report captures Rollout, AnalysisRun, pod, service, Argo CD, and event state.

### 2. Node drain

```bash
scripts/node-fail.sh drain
kubectl -n releasegates get pods -o wide
scripts/node-fail.sh recover
```

The script cordons the non-platform node and drains only `orders`/`catalog` pods. PDBs keep one replica available while a replacement schedules on the surviving node.

### 3. Teardown

```bash
scripts/local-down.sh
```

## Azure ephemeral session

The Azure path is the supported validation path and is intentionally gated by `ALLOW_AZURE=1`.

Prerequisites:

- Azure CLI authenticated to the intended subscription.
- Terraform initialized in `infra/`.
- Public GHCR images `ghcr.io/umar-shaikh/releasegates-orders:{v1,v2}` and `ghcr.io/umar-shaikh/releasegates-catalog:{v1,v2}`.
- Optional budget alert: set `TF_VAR_budget_contact_email` or create an untracked `infra/terraform.tfvars`.

Start an interactive self-cleaning session:

```bash
ALLOW_AZURE=1 scripts/azure-session.sh start
```

Or run the fully automated Azure validation and teardown:

```bash
ALLOW_AZURE=1 AZURE_NON_INTERACTIVE=1 scripts/azure-session.sh start
```

The script:

1. Verifies Azure login and refuses to touch existing ReleaseGates resource groups.
2. Verifies Terraform state is empty and GHCR images are available.
3. Provisions the ephemeral AKS cluster with Terraform local state.
4. Fetches kubeconfig, labels a platform node, and installs the platform stack.
5. Applies the Argo CD applications and waits for healthy Rollouts.
6. In non-interactive mode, runs `scripts/azure-validate.sh`: baseline smoke test, bad-release canary abort and rollback, and node drain/recovery.
7. Destroys Terraform resources and deletes both deterministic resource groups.
8. Runs `scripts/verify-cleanup.sh`.

Manual cleanup verification:

```bash
scripts/verify-cleanup.sh
```

Expected resource groups:

- `rg-releasegates-demo`
- `rg-releasegates-demo-nodes`

No `MC_*` AKS-managed resource group should remain.

## Cost and safety notes

- AKS is Free tier with exactly two small nodes and no ACR, no public ingress load balancer, and local Terraform state.
- Target session duration is roughly 20 to 35 minutes, with a typical compute/network cost around ₹5 to ₹9 depending on region, registry pulls, and current Azure pricing.
- The optional Azure budget alert is an alert, not a hard cap. The default region is `eastus` with `Standard_D2as_v4` nodes because the original `centralindia` `Standard_D2as_v5` family had a zero vCPU quota; verify current pricing and quotas before running.
- The node resource group is deterministic so cleanup is easy to verify.
- `AUTO_PUSH` behavior for image changes: `scripts/set-image.sh` commits and pushes to `origin` so Argo CD can sync. Use `--no-push` only when intentionally testing locally.

## CI

`.github/workflows/ci.yml`:

- runs `ruff` and `pytest` for both services on pushes and pull requests
- builds and pushes `v1` and `v2` images to GHCR on non-PR runs
- attempts to make the GHCR packages public; verify package visibility in GitHub if the API step is skipped

## Repository layout

```text
app/                     FastAPI services, tests, Dockerfiles
gitops/catalog/          Rollout, Services, VirtualService, PDB
gitops/orders/           Rollout, Services, VirtualService, PDB
gitops/platform/         Namespace, Istio Gateway, mTLS, AnalysisTemplate, loadgen
gitops/argocd/           Argo CD Applications
gitops/observability/    Grafana dashboard ConfigMap
gitops/values/           Helm values for platform components
infra/                   Terraform for ephemeral AKS
local/                   Kind configuration
scripts/                 Local bootstrap, demo, cleanup, and Azure session scripts
docs/                    Architecture and runbook notes
```

## Security and limitations

- This is an ephemeral demo lab, not a production platform.
- No public ingress, TLS certificates, or external DNS are configured. Access is via port-forward.
- Terraform uses local state, which is appropriate for a single operator demo but not for team use.
- `v2` is deliberately faulty. Do not treat it as a healthy release artifact.
- AKS resource provisioning and GHCR package visibility still depend on the Azure subscription and GitHub account permissions available to the operator.
