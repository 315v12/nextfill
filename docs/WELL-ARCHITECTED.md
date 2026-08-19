# AWS Well-Architected Review

A self-assessment of NextFill against the six pillars, including where it
falls short. A review that finds no gaps is a review that was not performed.

## Operational Excellence

| Practice | Implementation |
|---|---|
| Infrastructure as code | Terraform for all AWS resources; K8s manifests in Git |
| Observability | Prometheus metrics, 12 alerts, 3 recording rules, Grafana dashboard |
| Runbooks | One per alert, linked via `runbook_url` annotation |
| SLOs and error budget | [docs/SLO.md](SLO.md) — freshness 99.0%, explicit budget policy |
| Postmortems | [Template](POSTMORTEM_TEMPLATE.md); blameless, requires a *detect* action item |
| Decision records | [4 ADRs](adr/) documenting rejected alternatives |
| CI | Tests, YAML validation, `terraform validate`, secret scanning |

**Gap:** no automated rollback. Deploys are `kubectl apply`; recovery is manual
`rollout undo`. Acceptable at this scale, would not be at team scale.

## Security

| Practice | Implementation |
|---|---|
| Least privilege | Read-only portal sub-account recommended; app never writes |
| No hardcoded secrets | Gitignored, `kubectl create secret` preferred, CI blocks commits |
| Encryption at rest | EBS `encrypted = true` |
| Encryption in transit | HTTPS to portal; SSH tunnel for dashboards |
| Network minimization | SG defaults to `127.0.0.1/32`; kube API, Prometheus, exporter never exposed |
| IMDSv2 enforced | `http_tokens = "required"` — blocks SSRF credential theft |
| Container hardening | Non-root UID 10001, read-only rootfs, all capabilities dropped |
| Supply chain | Pinned dependency versions; pinned image tags |

**Gaps:** no secrets rotation automation (Secrets Manager would fix this); no
image vulnerability scanning in CI; K8s secrets are base64 at rest in etcd, not
envelope-encrypted with KMS.

## Reliability

| Practice | Implementation |
|---|---|
| Health checks | Liveness `/healthz`, readiness `/readyz` (503 until first good scrape) |
| Failure isolation | Portal treated as hostile; every failure degrades to stale, never to wrong |
| Graceful degradation | Last known snapshot served, but freshness alert makes staleness loud |
| Rebuild capability | `terraform apply` reconstructs the host in ~10 min |

**Gap, stated plainly:** single node, single replica, no HA, no multi-AZ. This
is a deliberate cost tradeoff ([ADR-0001](adr/0001-k3s-over-eks.md)) justified
by the fact that monitoring downtime delays observation without affecting any
ATM. It would be an unacceptable design for a system in the transaction path.

## Performance Efficiency

| Practice | Implementation |
|---|---|
| Right-sized | Requests 96Mi/50m; workload is I/O-bound on a 5-minute poll |
| Appropriate datastore | Prometheus TSDB, no relational DB ([ADR-0002](adr/0002-no-database.md)) |
| Efficient forecasting | `predict_linear` in the query layer, not a batch job |

**Gap:** no load testing. The "few hundred terminals" ceiling in
[ARCHITECTURE.md](ARCHITECTURE.md) is reasoned from cardinality, not measured.

## Cost Optimization

| Practice | Implementation |
|---|---|
| Free-tier target | One `t3.micro`, 20GB gp3, EIP attached (free while attached) |
| Managed-service avoidance where unjustified | K3s over EKS saves ~$73/mo of idle control plane |
| No idle datastore | Removing the DB removes a PVC and its backup cost |
| Cost-aware retention | Prometheus default retention; no remote write |

**Gap:** no billing alarm in the Terraform. An operator who widens a security
group or resizes an instance gets no warning. Worth adding.

## Sustainability

Single small instance sized to actual load; no over-provisioned capacity; poll
interval tuned to the decision horizon (five minutes, because fills are planned
on a multi-hour horizon) rather than to the fastest possible refresh.

---

## Summary of known gaps

1. No automated rollback
2. No secrets rotation automation
3. No image scanning in CI
4. Single node / no HA — deliberate, documented
5. No load testing to validate the scaling ceiling
6. No billing alarm

Items 1, 3, and 6 are small and worth doing. Item 2 needs AWS Secrets Manager
and the External Secrets Operator. Item 4 is a conscious tradeoff with a
documented migration path. Item 5 needs a synthetic provider that emits N
terminals — a natural extension of the demo provider.
