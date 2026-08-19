# Service Level Objectives

NextFill is a monitoring system, so its SLOs are about **trustworthiness of the
signal**, not uptime of a web page. A dashboard that is up but stale is worse
than one that is visibly down, because a stale dashboard is silently believed.

## Service Level Indicators

| SLI | Definition | Measured by |
|---|---|---|
| **Freshness** | Fraction of time the newest successful scrape is younger than 30 min | `time() - nextfill_last_scrape_success_timestamp_seconds` |
| **Scrape success rate** | Successful polls ÷ attempted polls | `nextfill_scrapes_total` vs `nextfill_scrape_errors_total` |
| **Fault detection latency** | Time from a fault appearing in the portal to an alert firing | poll interval + `for:` duration |
| **Exporter availability** | Fraction of scrapes where the target is up | `up{job="nextfill"}` |

## Objectives

| SLO | Target | Window | Rationale |
|---|---|---|---|
| Freshness < 30 min | **99.0%** | 30 days | A fill route is planned on a multi-hour horizon; 30 min of staleness never changes a same-day decision. |
| Scrape success rate | **95.0%** | 30 days | Portals have maintenance windows. Individual failures are tolerable because the next poll retries; sustained failure is what matters, and that is caught by the freshness SLO. |
| Fault detection latency (p95) | **< 20 min** | 30 days | 5 min poll + 10 min `for:` + evaluation. A jammed dispenser is revenue loss, but not a page-in-the-night. |
| Exporter availability | **99.5%** | 30 days | Single replica by design (see [ADR-0001](adr/0001-k3s-over-eks.md)); this budget accommodates node reboots and rollouts. |

## Error budget

The freshness SLO of 99.0% over 30 days allows **7 hours 12 minutes** of stale
data per month.

**Budget policy:**

- **> 50% remaining** — ship freely. Provider changes, new alert rules, cluster
  upgrades during business hours.
- **< 50% remaining** — no non-essential changes to the poller or provider
  layer. Reliability work takes priority.
- **Exhausted** — freeze all changes except fixes to the cause. Write a
  postmortem using [docs/POSTMORTEM_TEMPLATE.md](POSTMORTEM_TEMPLATE.md) before
  resuming feature work.

Budget is consumed overwhelmingly by *provider* failures — portal layout
changes, credential expiry, processor outages — not by the exporter itself.
That is expected and it is why the provider contract mandates loud failure.

## What is deliberately NOT an SLO

- **Accuracy of the reported cash figure.** NextFill reports what the portal
  said. If the portal is wrong, NextFill is wrong, and no amount of engineering
  here fixes that. See [DISCLAIMER.md](../DISCLAIMER.md).
- **Dashboard render latency.** Grafana is a human-driven read path; a slow
  panel does not cause a missed fill.
- **Multi-region availability.** Explicitly out of scope — see
  [ADR-0001](adr/0001-k3s-over-eks.md).

## Recording rules

```promql
# Freshness SLI as a 0/1 series, for burn-rate alerting
nextfill:freshness_ok:ratio =
  (time() - max(nextfill_last_scrape_success_timestamp_seconds) < 1800)

# Scrape success ratio over 1h
nextfill:scrape_success:ratio_1h =
  1 - (
    sum(rate(nextfill_scrape_errors_total[1h]))
    / clamp_min(sum(rate(nextfill_scrapes_total[1h])), 0.0001)
  )
```
