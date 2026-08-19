# Runbook: TerminalOffline

## What it means

`nextfill_terminal_up == 0` for 15 minutes — the portal reports the terminal as
not communicating or out of service.

## Impact

**Revenue is fully stopped at that location.** This is the highest
business-impact alert in the system. A terminal that is offline earns nothing
and, at a retail host site, damages the relationship with the host.

## Triage

1. **Is it only this terminal?**
   ```promql
   count(nextfill_terminal_up == 0) / count(nextfill_terminal_up)
   ```
   If most of the fleet went offline at once, suspect the processor's network
   or your provider misreporting status — not the machines.

2. **Check correlated faults:**
   ```promql
   nextfill_terminal_fault{terminal_id="TRM-XXXX"} == 1
   ```
   `comms_failure` → connectivity. `power_failure` → site power.
   `cassette_empty` → it went out of service on its own, which is expected
   behavior and needs a fill, not a repair call.

3. **Check the host site.** Most "offline" ATMs at retail locations are a
   tripped breaker, an unplugged network cable, or a closed store — not a
   hardware fault. Call the host before dispatching a technician.

## Escalation

| Elapsed | Action |
|---|---|
| 15 min | Alert fires. Check portal and correlated faults. |
| 1 hour | Call the host site. |
| 4 hours | Dispatch a technician or drive out. |
| 24 hours | Notify the processor; open a ticket for SLA credit if applicable. |
