# Runbook: NextFillScrapeStale

> **This is the most important alert in the system.** While it is firing, every
> cash figure on every dashboard is unreliable. Do not plan a route from stale
> data.

## What it means

No provider fetch has succeeded in over 30 minutes. NextFill is still running
and still serving its last known snapshot — which is exactly why this is
dangerous. The dashboard looks normal. It is not.

## Impact

Cash levels, fault states, and fill predictions are frozen at the last good
scrape. A terminal that has since emptied will still show as stocked.

## Triage

1. **Confirm the exporter is alive:**
   ```bash
   kubectl -n nextfill get pods
   kubectl -n nextfill exec deploy/nextfill -- curl -s localhost:8080/readyz
   ```
   `readyz` returns the last error string — start there.

2. **Read the logs:**
   ```bash
   kubectl -n nextfill logs deploy/nextfill --tail=100 | grep -i "scrape failed\|scrape crashed"
   ```

3. **Classify by `nextfill_scrape_errors_total{reason=...}`:**

   | reason | Likely cause | Action |
   |---|---|---|
   | `provider_error` | Login failed, or portal layout changed | Go to step 4 |
   | `ConnectionError` / `Timeout` | Processor portal down or network egress blocked | Check portal in a browser; verify SG egress |
   | `SSLError` | TLS interception or expired cert on their side | Confirm from another network |
   | anything else | Bug in the provider | Check the traceback in logs |

4. **Test the credential by hand.** Log into the portal in a browser with the
   same account. If the password expired or the account is locked, that is your
   cause — rotate and update the secret:
   ```bash
   kubectl -n nextfill delete secret nextfill-portal
   kubectl -n nextfill create secret generic nextfill-portal \
     --from-literal=PORTAL_USERNAME='...' --from-literal=PORTAL_PASSWORD='...'
   kubectl -n nextfill rollout restart deploy/nextfill
   ```

5. **If the portal layout changed**, the provider's selectors need updating.
   Save the current page HTML, adjust the parser, and add a fixture test so the
   same break is caught in CI next time.

## Mitigation while broken

Fall back to your processor's portal or app directly for route planning. Do not
silence this alert — silencing it converts a known-bad state into an unknown-bad
state.

## Prevention

- Alert on `NextFillScrapeErrorRate` too; it fires *before* staleness crosses
  30 minutes and gives you lead time.
- Prefer an official API or settlement-file feed over HTML scraping.
- Use a service account whose password does not expire on a 90-day cycle.
