# Capacity: what actually fits on a t3.micro

Measured on AWS in August 2026, not estimated.

## The failure

Deployed K3s to a `t3.micro` with no swap. The API server became unreachable:

```
E0817 03:00:21 memcache.go:265] couldn't get current server API group list:
  Get "https://127.0.0.1:6443/api?timeout=32s": net/http: TLS handshake timeout
```

That error is the **last** symptom in a chain, not the cause.

## The diagnosis

```
$ free -h
               total        used        free      shared  buff/cache   available
Mem:           911Mi       874Mi        62Mi       3.7Mi       115Mi        37Mi
Swap:             0B          0B          0B

$ uptime
 03:01:10 up 4 min,  load average: 4.59, 2.67, 1.12
```

**37Mi available on a 911Mi box. Load average 4.59 on a single vCPU.**

The K3s journal showed exactly what that did:

```
Slow SQL: SELECT ... FROM kine WHERE ... duration=3.767543873s
kubelet.go:2809 "Housekeeping took longer than expected"
  expected="1s" actual="30.753s"
controller.go:251 "Failed to update lease" err="context deadline exceeded"
```

kine is K3s's SQLite-backed etcd shim. Queries that should take milliseconds
took 3.7 seconds. The kubelet ran 30x behind schedule.

## The causal chain

```
memory exhaustion
  → page cache evicted, disk thrashing
    → kine (SQLite) queries take seconds
      → API server request handlers time out
        → kubelet can't update node lease
          → TLS handshakes never complete
            → kubectl fails
```

Worth internalizing: the error you see first is rarely where the problem is.

## The mitigation

2GB swap file, `vm.swappiness=10`, plus dropping Traefik and metrics-server:

```
Mem:           911Mi       628Mi        65Mi       2.2Mi       388Mi       282Mi
Swap:          2.0Gi       594Mi       1.4Gi
load average: 1.59, 2.54, 1.47
```

Available memory went 37Mi → 282Mi. 594Mi of cold pages moved to swap. Load
average's 1-minute figure dropped **below** its 5-minute figure — the queue was
draining rather than growing.

`terraform/user_data.sh` now creates swap **before** K3s starts, so a fresh
build never enters this state.

> Kubernetes officially expects swap disabled — the scheduler's memory
> accounting assumes it isn't there, so pods can get slow instead of getting
> OOMKilled, which makes failures muddier. Acceptable trade for a single-node
> learning cluster. Not acceptable in production.

## What fits, measured

| Workload | Fits on t3.micro (911Mi + 2G swap)? |
|---|---|
| K3s control plane + kubelet | Yes, ~500Mi |
| NextFill exporter | Yes, ~90Mi |
| Prometheus (6h retention, 1 target) | Yes, ~150Mi |
| Grafana | Yes, ~120Mi |
| **All of the above together** | **Yes, with swap** |
| kube-prometheus-stack (Operator, Alertmanager, node-exporter, kube-state-metrics) | **No** |
| Traefik | Marginal — its install job failed repeatedly under memory pressure |

## Sizing guidance

| Instance | RAM | Cost | Verdict |
|---|---|---|---|
| t3.micro | 1GB | Free tier | Works with swap and a trimmed stack. What this repo targets. |
| t3.small | 2GB | ~$15/mo | What the workload actually wants. Room for the full Operator stack. |
| t3.medium | 4GB | ~$30/mo | Comfortable; unnecessary for one operator's route. |

The scaling limit here is **metric cardinality**, not terminal count. Each
terminal adds a handful of series. Hundreds of terminals would be fine;
hundreds of *labels per terminal* would not.
