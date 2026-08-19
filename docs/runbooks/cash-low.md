# Runbook: TerminalCashLow / TerminalCashCritical / TerminalPredictedEmpty24h

## What it means

- **CashLow** — below $2,000 (configurable via `LOW_CASH_DOLLARS`).
- **CashCritical** — below $500. Large withdrawals will start failing.
- **PredictedEmpty24h** — `predict_linear` over the last 6h of drawdown
  projects zero within a day.

## Before acting: verify freshness

```bash
curl -s localhost:8080/readyz
```

If `NextFillScrapeStale` is also firing, **this alert is based on stale data**
and the real level may be far lower. Resolve staleness first.

## Action

1. Check `/api/next-fill` for the full route ranked by urgency — if several
   terminals are low, one trip may cover them.
   ```bash
   curl -s localhost:8080/api/next-fill | jq
   ```
2. Confirm the balance in the portal directly before dispatching. NextFill is
   a scheduling aid, not a system of record.
3. Schedule the fill. Bundle any `info`-severity consumables alerts
   (receipt paper) for the same terminal into the same visit.

## False positives

- **A terminal serviced but not yet reflected in the portal.** Processors
  update on their own schedule; the alert clears on the next successful scrape.
- **`PredictedEmpty24h` after an unusual spike.** A single busy afternoon can
  skew a 6h linear fit. The `for: 30m` clause absorbs most of this. If your
  route is bursty, widen the prediction window to `[12h]`.

## Tuning

Thresholds are per-deployment, not per-terminal, which is a known limitation
for mixed routes — a $12k airport kiosk and a $1.4k gas station should not share
a threshold. Per-terminal thresholds are tracked as future work; today the
workaround is `predict_linear`, which is inherently relative to each machine's
own drawdown rate.
