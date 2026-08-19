# Postmortem: <short title>

**Date:** YYYY-MM-DD · **Duration:** Xh Ym · **Author:** <name>
**Error budget consumed:** X% of the monthly freshness budget

## Summary

Two or three sentences. What broke, who noticed, how long it lasted.

## Impact

Concrete and quantified. Terminals affected, hours of stale data, fills missed,
estimated revenue impact. If nobody was affected, say so plainly.

## Timeline

| Time (UTC) | Event |
|---|---|
| | Change deployed / condition began |
| | Alert fired |
| | Human acknowledged |
| | Root cause identified |
| | Mitigation applied |
| | Resolved |

## Root cause

The technical chain of causation. Prefer "the login POST began returning a 302
to an interstitial page, which the provider parsed as a successful login" over
"the scraper broke."

## Detection

How did we find out — alert, dashboard, or a human noticing an empty machine?
**If a human noticed before an alert fired, that is itself an action item.**

## What went well

Genuinely. Fast rollback, good runbook, clear alert.

## What went poorly

Blameless. Systems and processes, not people.

## Action items

| Action | Type | Owner | Due |
|---|---|---|---|
| | prevent / detect / mitigate | | |

Every postmortem should produce at least one **detect** item. If the answer to
"how would we know sooner?" is "we wouldn't," that is the highest-value fix.
