# Architecture

![ReleaseGates architecture](images/architecture.png)

## Goals

ReleaseGates is designed as a focused portfolio lab:

1. Prove GitOps and progressive delivery in a short-lived Azure AKS session.
2. Keep the cloud proof small, reproducible, and self-cleaning.
3. Prefer operational signal over application complexity.

## Application lane

- `orders` depends on `catalog` over cluster DNS.
- Both are stateless FastAPI services with `/healthz`, `/readyz`, `/metrics`.
- Prometheus counters and histograms include `service`, `version`, `method`, `path`, and `status`.
- `v1` images are healthy. `v2` images inject a 100% fault rate to make canary failure deterministic.

## Traffic and mesh

- Namespace `releasegates` has `istio-injection: enabled`.
- `PeerAuthentication` applies `STRICT` mTLS.
- The Istio ingress gateway is `ClusterIP`; access is through port-forward.
- Host-level Istio traffic splitting uses a root Service (`orders`/`catalog`), stable/canary Services, and one VirtualService per application.
- Argo Rollouts owns the stable/canary Service selectors and the VirtualService weights.
- The load generator calls the ingress gateway continuously so every canary gets enough traffic for analysis.

## Progressive delivery

Each Rollout has:

- `20% -> pause 45s -> 50% -> pause 45s -> 100%`
- a shared `AnalysisTemplate` using the self-hosted Prometheus
- three analysis metrics: 5xx error ratio, non-zero traffic, and p95 latency
- automatic abort on analysis failure

The AnalysisTemplate queries Istio destination telemetry (`istio_requests_total` and `istio_request_duration_milliseconds_bucket`) filtered by `destination_canonical_service`, so it measures both stable and canary traffic without exposing plaintext application ports through strict mTLS.

## Platform placement and node drain

- One node is labeled `releasegates.io/platform=true`.
- Core platform workloads use that label as a node selector.
- Application Rollouts use soft hostname topology spreading and PDBs with `minAvailable: 1`.
- The node-drain script cordons the other node and drains only `app in (orders,catalog)` pods, demonstrating rescheduling without disrupting the observability/control plane components.

## Azure resource model

- One workload resource group: `rg-releasegates-demo`.
- One deterministic AKS node resource group: `rg-releasegates-demo-nodes`.
- AKS Free tier, exactly two `Standard_D2as_v4` nodes in `eastus`, 64 GB managed OS disks, no autoscaling.
- Azure CNI overlay with small pod/service CIDRs.
- No ACR, no public ingress, no Log Analytics/Container Insights.
- Terraform state is local and git-ignored; `.terraform.lock.hcl` is tracked.
- The optional consumption budget is an alert, not an enforcement cap.

## Cleanup model

`azure-session.sh` requires `ALLOW_AZURE=1`, refuses pre-existing ReleaseGates resource groups, and installs an exit/INT/TERM trap before Terraform apply. Cleanup runs Terraform destroy, then deletes both deterministic resource groups with `az group delete --yes --no-wait`, waits for them to disappear, and calls `verify-cleanup.sh`.
