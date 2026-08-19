# NextFill

**Self-hosted ATM fleet monitoring on Kubernetes.** Know which machine needs
cash before it runs dry — and know when the monitoring itself has stopped
telling you the truth.

Terraform-provisioned AWS, single-node K3s, a Prometheus exporter, alert rules
with runbooks, and Grafana. Reproducible from nothing in about five minutes,
inside the AWS free tier.

```
Data source ──► Provider ──► Flask exporter ──► Prometheus ──► Alertmanager
 (bring your own)                 │                  │
                                  └ /api/next-fill   └ Grafana
```

A **demo provider** simulates a five-ATM route, so the whole stack runs end to
end with no credentials and nothing to configure:

```bash
DEMO_START_HOURS=22 DEMO_SPEED=30 docker compose up --build
```

Full AWS deploy: **[START_HERE.md](START_HERE.md)**

---

## The design problem

A monitoring system that is **down** tells you it is down. A monitoring system
that is **stale** tells you everything is fine.

For an ATM route those look identical on a dashboard — "no terminals need
attention" and "the scraper broke two hours ago" render the same. The second
one is what causes a skipped fill and an empty machine.

So the whole system is built to make silence loud:

- `BaseProvider.validate()` turns an empty or malformed result into an
  **exception**, never an empty fleet. A provider author has to work to make it
  fail silently.
- **Freshness is the primary SLI**, not uptime. `NextFillScrapeStale` is the
  highest-severity alert in the project.
- `/readyz` returns **503 until a trustworthy scrape lands**, so Kubernetes
  pulls the pod from the Service rather than serving stale metrics.
- Status reflects **what the data source reported** — no invented staleness
  heuristics that assert a state the system of record never claimed.

## Infrastructure

**Terraform** — S3 remote state with locking, EC2, security group with rules as
separate resources (inline blocks are authoritative and delete rules added
during an incident), IMDSv2 required, encrypted EBS, Elastic IP. Inbound is SSH
from one IP; a validation block **refuses `0.0.0.0/0` outright**.

**Kubernetes** — namespace, ConfigMap, Secret, Deployment with split
liveness/readiness probes, resource requests and limits, non-root UID,
read-only root filesystem, all capabilities dropped, ClusterIP Service.

**Observability** — Prometheus with 12 alert rules and 3 SLI recording rules,
every alert carrying a `runbook_url` that **CI verifies exists**. Grafana with
an auto-provisioned dashboard.

**Operations** — SLOs with an error budget policy, a runbook per alert, five
ADRs documenting rejected alternatives, a blameless postmortem template, and a
Well-Architected self-review that lists what's still missing.

## Metrics

| Metric | Description |
|---|---|
| `nextfill_terminal_cash_available_dollars` | Dispensable cash, labelled by terminal and location |
| `nextfill_terminal_up` | 1 when online and in service |
| `nextfill_terminal_fault` | 1 per active fault (`cassette_low`, `dispenser_jam`, `comms_failure`, …) |
| `nextfill_terminal_hours_since_contact` | Observation only — does **not** set status |
| `nextfill_last_scrape_success_timestamp_seconds` | **Freshness. Alert on this first.** |
| `nextfill_scrape_errors_total` | Failures by reason |

## Alerts

Twelve rules in three groups — scrape health, cash, and faults — including
`TerminalPredictedEmpty24h`, which uses `predict_linear` over the 6h drawdown
trend to give a day of lead time.

The alert *logic* is unit-tested with `promtool` against synthetic time series,
asserting exact labels and annotations:

```bash
cd tests/prometheus && promtool test rules alert_tests.yml
```

## Bring your own data source

NextFill ships **no processor integrations** — every ATM processor has a
different portal, and whether automated access is permitted is between an
operator and their processor. See
[ADR-0004](docs/adr/0004-no-bundled-providers.md).

Write one class in `app/providers/local.py` (gitignored, auto-discovered),
implement `fetch()`, run with `PROVIDER=local`. Contract in
[docs/PROVIDERS.md](docs/PROVIDERS.md).

## Notable engineering decisions

| Decision | Why |
|---|---|
| [K3s over EKS](docs/adr/0001-k3s-over-eks.md) | EKS bills ~$73/mo for an idle control plane. Same API, same manifests. |
| [No database](docs/adr/0002-no-database.md) | Prometheus is already a time-series store; `predict_linear` replaces a forecasting table. |
| [Single worker](docs/adr/0003-single-worker.md) | The poller is in-process state — N workers means N concurrent logins and N divergent registries. |
| [No bundled providers](docs/adr/0004-no-bundled-providers.md) | Scrapers rot on a vendor's schedule; fixtures leak identifiers. |
| [Swap on t3.micro](docs/adr/0005-swap-on-micro.md) | Measured: 911Mi RAM starved K3s. See [CAPACITY.md](docs/CAPACITY.md). |

## Known gaps

Listed in full in [WELL-ARCHITECTED.md](docs/WELL-ARCHITECTED.md): no automated
rollback, no secrets rotation, no image scanning in CI, single node with no HA
(deliberate, with a documented migration path), no load testing, no billing
alarm.

## License

MIT. Not affiliated with any ATM processor or manufacturer.
See [DISCLAIMER.md](DISCLAIMER.md).
