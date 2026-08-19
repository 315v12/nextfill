# Runbooks

Every alert in `k8s/prometheus-rules.yaml` carries a `runbook_url` annotation
pointing here. An alert without a runbook is an alert that wakes someone up
with no idea what to do.

Each runbook answers four questions: **what fired, what it means, what to check,
what to do.**

| Alert | Severity | Runbook |
|---|---|---|
| `NextFillScrapeStale` | critical | [scrape-stale.md](scrape-stale.md) |
| `NextFillExporterDown` | critical | [exporter-down.md](exporter-down.md) |
| `NextFillScrapeErrorRate` | warning | [scrape-errors.md](scrape-errors.md) |
| `TerminalCashLow` / `TerminalCashCritical` | warning / critical | [cash-low.md](cash-low.md) |
| `TerminalPredictedEmpty24h` | warning | [cash-low.md](cash-low.md) |
| `TerminalOffline` | critical | [terminal-offline.md](terminal-offline.md) |
| `TerminalCassetteLow` / `TerminalCassetteEmpty` | warning / critical | [cassette.md](cassette.md) |
| `TerminalHardFault` | critical | [hard-fault.md](hard-fault.md) |

## Severity contract

- **critical** — revenue is stopped, or the monitoring signal cannot be
  trusted. Act now.
- **warning** — action needed within a business day. Batch it into the next
  route.
- **info** — bundle with the next scheduled visit. Never page.
