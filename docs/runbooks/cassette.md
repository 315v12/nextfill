# Runbook: TerminalCassetteLow / TerminalCassetteEmpty

## What it means

The terminal itself is reporting a cassette condition, distinct from a computed
cash threshold. `cassette_empty` means the machine has taken itself out of
service.

## Why this differs from CashCurrentLow

`TerminalCashLow` is *our* threshold applied to a reported balance.
`TerminalCassetteLow` is the *machine's own* sensor. When they disagree, trust
the machine — a cassette can jam or misfeed with notes still counted as present.

## Action

- **cassette_low** — schedule into the next route. Warning severity, business
  day response.
- **cassette_empty** — the machine is down. Treat as `TerminalOffline`: revenue
  is stopped, fill today.

## If the fault persists after a fill

A cassette reporting low immediately after being loaded points at hardware, not
cash:
- Note-counting sensor failure
- Cassette not fully seated
- Wrong cassette type for the denomination configured
- Currency-quality rejects accumulating

Escalate to your service vendor rather than refilling again.
