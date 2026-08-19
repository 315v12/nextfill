# ADR-0002: Prometheus is the only datastore

**Status:** Accepted · **Date:** 2026-08

## Context

NextFill needs history to answer "is this terminal trending toward empty?" The
conventional design is a relational database of point-in-time balance readings
plus a query to compute the trend.

## Decision

No application database. Prometheus stores the time series; trend prediction
uses `predict_linear` in the alert rule.

## Rationale

- The data is *already* a time series with the exact shape Prometheus is built
  for: numeric gauges, low cardinality, regular interval.
- `predict_linear(nextfill_terminal_cash_available_dollars[6h], 86400) < 0` is
  the entire forecasting feature. A Postgres implementation would be a schema,
  a migration tool, a retention job, a backup story, and a regression query, to
  produce the same number less well.
- Removing the database removes a stateful workload, a PVC, a backup
  requirement, and a failure mode — on a single-node cluster, all four matter.

## Consequences

**Accepted:**
- History is bounded by Prometheus retention (default 15 days). Year-over-year
  seasonality analysis is not possible without adding remote write.
- Restarting Prometheus without persistent storage loses history, and
  `predict_linear` needs its window to refill before prediction alerts work
  again. The `for: 30m` clause partially masks this.
- Linear extrapolation is a crude model. It will misfire on bursty routes. This
  is accepted because the alternative — a seasonal model — is a much larger
  project for a marginal gain over "tell me a day early."

**If this needs revisiting:** the trigger is an operator wanting multi-month
trend analysis or per-terminal learned thresholds. The migration is Prometheus
remote-write to Thanos or Amazon Managed Prometheus, not a relational database.
