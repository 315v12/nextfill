# Runbook: NextFillScrapeErrorRate

## What it means

Provider fetches have been failing for 15 minutes, but at least one recent
scrape may still have succeeded — so freshness has not yet crossed 30 minutes.

**This is your early warning.** Fixing it here prevents `NextFillScrapeStale`.

## Triage

```bash
kubectl -n nextfill logs deploy/nextfill --tail=50 | grep -i "scrape failed"
```

```promql
sum by (reason) (rate(nextfill_scrape_errors_total[1h]))
```

Then follow [scrape-stale.md](scrape-stale.md) step 3 onward — the reason
taxonomy and remediation are identical.

## Common benign cause

Many processor portals run a nightly maintenance window. If errors cluster at
the same hour daily, that is expected. Either accept the error-budget spend or
add a `for:` clause long enough to ride through the window — do not silence the
alert permanently.
