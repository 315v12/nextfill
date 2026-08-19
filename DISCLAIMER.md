# Disclaimer

**Do not skip a physical fill or service call because NextFill says a terminal
is fine.**

NextFill reports what a processor portal said, the last time it was
successfully read. That is not the same as what is physically inside the
machine right now. Data can be wrong or stale because:

- the portal itself reports a stale or incorrect balance
- a scrape silently failed and the last good snapshot is hours old
- the portal changed its layout and parsing broke
- cash was dispensed, jammed, or retracted since the last poll
- a cassette was serviced without the portal being updated

The `NextFillScrapeStale` alert exists precisely because a broken monitor and
a healthy route look identical from the dashboard. **Configure alerting before
you rely on this for route planning.** If you are not receiving alerts, you are
not being told when the data stops being true.

NextFill is provided as-is under the MIT License, with no warranty. The authors
are not liable for missed fills, machine downtime, lost revenue, cash shortages,
or any other loss arising from use of this software. Treat it as one input into
your route decisions, not as a system of record.
