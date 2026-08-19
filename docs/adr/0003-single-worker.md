# ADR-0003: Single gunicorn worker, scaled by threads

**Status:** Accepted · **Date:** 2026-08

## Context

Gunicorn's default deployment advice is multiple worker *processes*. NextFill
runs one, with eight threads, and the Deployment sets `replicas: 1` with
`strategy: Recreate`.

## Decision

One process, one replica. Concurrency comes from threads only.

## Rationale

Two independent reasons, either sufficient on its own:

1. **The poller is in-process state.** Each worker would run its own polling
   thread, meaning N concurrent authenticated sessions against the processor
   portal every interval. Some portals invalidate prior sessions on new login,
   so workers would actively evict each other. Others would simply see it as
   suspicious traffic.

2. **`prometheus_client` registries are per-process.** With N workers, a scrape
   of `/metrics` hits whichever worker the load balancer picks, returning that
   worker's view. Gauge values would appear to jump between scrapes.

The multiprocess mode in `prometheus_client` exists to solve (2), but it does
not solve (1), and it adds a shared directory of mmap files — state on a
container whose root filesystem is deliberately read-only.

## Consequences

**Accepted:**
- Throughput ceiling of one process. Irrelevant: the read path is a handful of
  Grafana queries per minute against an in-memory snapshot.
- `Recreate` strategy means a few seconds of downtime per deploy rather than a
  rolling update. Budgeted in the 99.5% exporter availability SLO.
- Vertical scaling only. Acceptable to well past a thousand terminals — the
  poll is I/O-bound on the portal, not CPU-bound locally.

**The correct fix if this ever binds:** extract the poller from the web process
into a CronJob that writes to a shared store, then scale the read path
independently. That is a real refactor, not a config change, and it should not
be undertaken to solve a problem nobody has.
