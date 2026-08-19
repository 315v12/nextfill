# ADR-0005: Enable swap on the K3s node

**Status:** Accepted · **Date:** 2026-08

## Context

Kubernetes documentation says to disable swap. K3s on a `t3.micro` (911Mi
usable) exhausted memory during startup and the API server became unreachable
— see [docs/CAPACITY.md](../CAPACITY.md) for the measurements.

## Decision

Create a 2GB swap file with `vm.swappiness=10` in `user_data.sh`, before K3s
installs.

## Rationale

- The alternative is a larger instance, which leaves free tier (~$15/mo for
  t3.small). This project's stated goal is a $0 self-hostable stack.
- The workload is I/O-bound on a 5-minute portal poll, not CPU-bound. Cold
  pages sitting in swap cost nothing here.
- `swappiness=10` keeps the kernel preferring RAM, using swap only under real
  pressure. Measured result: 594Mi of cold pages evicted, 282Mi available,
  load average draining.

## Consequences

**Accepted:**
- The scheduler's memory accounting doesn't know about swap, so a pod that
  should be OOMKilled may instead go slow. That makes failures muddier to
  diagnose — a real cost, accepted knowingly.
- Not a production pattern. Documented as such.

**Rejected alternatives:**
- **Bigger instance** — correct answer for production; leaves free tier.
- **No monitoring stack** — would remove the reason the project exists.
- **Reduce resource requests** — treats the symptom; the node genuinely
  doesn't have the memory.
