# Runbook: NextFillExporterDown

## What it means

Prometheus cannot scrape `/metrics`. The exporter process or pod is unavailable.

## Impact

Total loss of ATM visibility. Unlike `NextFillScrapeStale`, this failure is
*visible* — panels go empty rather than showing stale values — which makes it
less dangerous but no less urgent.

## Triage

```bash
kubectl -n nextfill get pods -o wide
kubectl -n nextfill describe pod -l app=nextfill | tail -30
kubectl -n nextfill logs deploy/nextfill --previous --tail=50
```

| Symptom | Cause | Fix |
|---|---|---|
| `CrashLoopBackOff` | Bad config or provider import error | Check `--previous` logs; fix the ConfigMap |
| `OOMKilled` | Memory limit too low for the fleet size | Raise `resources.limits.memory` |
| `ImagePullBackOff` | Image missing or registry auth | Verify the tag exists; re-run `scripts/build.sh` |
| `Pending` | Node has no capacity | `kubectl describe node`; single-node cluster is full |
| Pod healthy but target down | ServiceMonitor label mismatch | Confirm `release: prometheus` label matches your Helm release |

## Note on the single replica

`replicas: 1` with `strategy: Recreate` is deliberate — the poller is
stateful in-process and concurrent replicas would mean concurrent portal
logins. A brief gap during rollout is expected and is budgeted into the 99.5%
availability SLO. See [ADR-0003](../adr/0003-single-worker.md).
