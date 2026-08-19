# Architecture

```
                       ┌──────────────────────────────┐
                       │  Processor portal / API      │  (external, untrusted,
                       └──────────────┬───────────────┘   changes without notice)
                                      │ HTTPS, read-only creds
                                      │ every POLL_INTERVAL_SECONDS
   ┌──────────────────────────────────▼──────────────────────────────────┐
   │  NextFill exporter  (Flask + gunicorn, 1 worker / 8 threads)        │
   │                                                                     │
   │   Provider.fetch() ──► validate() ──► Terminal[] ──► metrics.publish│
   │        │                   │                                        │
   │        │                   └── empty or malformed ⇒ ProviderError   │
   │        │                        (never an empty route)              │
   │        ▼                                                            │
   │   /metrics  /readyz  /api/terminals  /api/next-fill                 │
   └──────────────────────────────────┬──────────────────────────────────┘
                                      │ scrape 60s
                       ┌──────────────▼───────────────┐
                       │  Prometheus (TSDB + rules)   │
                       └───────┬──────────────┬───────┘
                               │              │
                  ┌────────────▼───┐   ┌──────▼─────────┐
                  │  Alertmanager  │   │    Grafana     │
                  └────────────────┘   └────────────────┘

   All of the above: one K3s node, one free-tier EC2 instance, Terraform-managed.
```

## Trust boundary

The portal is the only external dependency and it is treated as hostile: it can
be down, slow, wrong, or restructured at any time. Every failure mode below
originates there.

## Failure modes

| Failure | Detected by | Blast radius | Recovery |
|---|---|---|---|
| Portal down | `NextFillScrapeErrorRate` → `NextFillScrapeStale` | Stale data only | Automatic on next poll |
| Portal layout changed | `ProviderError` → stale alert | Stale data only | Manual: fix selectors |
| Credentials expired | `ProviderError` → stale alert | Stale data only | Rotate secret, restart |
| **Silent partial parse** | `validate()` at fetch time | **Would be: false confidence** | Prevented by design |
| Exporter OOM/crash | `NextFillExporterDown` | Total visibility loss, visible | K8s restarts pod |
| Node loss | `NextFillExporterDown` | Total visibility loss | `terraform apply` rebuild |
| Prometheus data loss | Gaps in panels | History + prediction window lost | Refills over 6h |

The fourth row is the one the design is organized around. Every other failure
is *visible*; a silent partial parse would be *invisible and confidently wrong*,
which is why `validate()` is mandatory in the provider contract and why
freshness is the primary SLI.

## Why freshness is the primary SLI

A monitoring system that is down tells you it is down. A monitoring system that
is stale tells you everything is fine. The second failure mode is the one that
causes an operator to skip a fill and find an empty machine. Every design choice
in NextFill — fail-loud validation, the freshness gauge, `readyz` returning 503
until a good scrape lands — exists to convert silent staleness into a loud
failure.

## Scaling path

Current design is validated to roughly a few hundred terminals on one
`t3.micro`. Beyond that, in order:

1. **Poll interval and cardinality first.** Most growth pain is metric
   cardinality, not CPU. Drop the `location` label from high-churn series
   before adding hardware.
2. **Vertical.** `t3.small` doubles memory; Prometheus is the memory consumer,
   not the exporter.
3. **Split the poller** out of the web process into a CronJob
   ([ADR-0003](adr/0003-single-worker.md)) so the read path can scale
   independently.
4. **Managed services.** Amazon Managed Prometheus + Managed Grafana, exporter
   on EKS or ECS ([ADR-0001](adr/0001-k3s-over-eks.md)).

Steps 1 and 2 cover almost every realistic ATM route. Steps 3 and 4 are for a
processor-scale fleet, not an operator-scale one.
