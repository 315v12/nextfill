# Runbook: TerminalHardFault

Covers `dispenser_jam`, `card_reader_fault`, `comms_failure`, `power_failure`.

## Impact by fault

| Fault | Impact | Typical response |
|---|---|---|
| `dispenser_jam` | Machine down; possible cash exposure | Same-day service call |
| `card_reader_fault` | Machine down; card capture risk | Same-day; check for retained cards |
| `comms_failure` | Machine down; transactions declined | Check site network first — often not hardware |
| `power_failure` | Machine down | Site issue; call host before dispatching |

## Triage

```promql
nextfill_terminal_fault{fault=~"dispenser_jam|card_reader_fault|comms_failure|power_failure"} == 1
```

1. Cross-check `nextfill_terminal_up` — a hard fault with the terminal still
   `up` may be transient and self-clearing.
2. Check how long it has been firing. `comms_failure` that clears within
   minutes is usually a flapping site connection, not a fault.
3. For `dispenser_jam`, treat as a cash-handling event: reconcile the cassette
   count against the portal's dispensed total when you service it.

## Note on card capture

A `card_reader_fault` can mean a customer's card is retained inside the
machine. Prioritize accordingly — that is a person standing at your ATM without
their card, and it is a compliance issue as much as a hardware one.
