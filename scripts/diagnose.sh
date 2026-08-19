#!/usr/bin/env bash
# Walks the standard troubleshooting ladder against the nextfill namespace.
# Read the OUTPUT, not just the exit code — this is a teaching tool as much as
# a diagnostic. Each section maps to a step in docs/K8S_EXPLAINED.md §5.
set -uo pipefail
NS="${NS:-nextfill}"
MON_NS="${MON_NS:-monitoring}"

hr() { printf '\n\033[1m── %s ──\033[0m\n' "$1"; }

hr "1. Pod state (what)"
kubectl -n "$NS" get pods -o wide 2>&1

hr "2. Recent events (why) — most valuable output here"
kubectl -n "$NS" get events --sort-by=.lastTimestamp 2>&1 | tail -15

hr "3. Container restarts and last termination reason"
kubectl -n "$NS" get pods -o json 2>/dev/null | python3 -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: print("  no pods"); sys.exit()
for p in d.get("items",[]):
    for cs in p["status"].get("containerStatuses",[]):
        print(f"  {p[\"metadata\"][\"name\"]}: restarts={cs[\"restartCount\"]} ready={cs[\"ready\"]}")
        last=cs.get("lastState",{}).get("terminated")
        if last:
            print(f"    last exit: code={last.get(\"exitCode\")} reason={last.get(\"reason\")}")
            if last.get("reason")=="OOMKilled":
                print("    -> raise resources.limits.memory")
'

hr "4. Service endpoints (THE label-mismatch test)"
EP=$(kubectl -n "$NS" get endpoints nextfill -o jsonpath='{.subsets[*].addresses[*].ip}' 2>/dev/null)
if [ -z "$EP" ]; then
  echo "  NONE — no ready pod matches the Service selector."
  echo "  Compare:"
  kubectl -n "$NS" get svc nextfill -o jsonpath='    service selector: {.spec.selector}{"\n"}' 2>/dev/null
  kubectl -n "$NS" get pods --show-labels 2>/dev/null | tail -n +2 | awk '{print "    pod labels:      "$NF}'
  echo "  (A pod that is Running but not Ready is also excluded — check readiness.)"
else
  echo "  OK: $EP"
fi

hr "5. Application readiness (reports its own last error)"
kubectl -n "$NS" exec deploy/nextfill -- \
  python -c "import urllib.request;print(urllib.request.urlopen('http://127.0.0.1:8080/readyz').read().decode())" 2>&1 | head -5

hr "6. Recent app logs"
kubectl -n "$NS" logs -l app=nextfill --tail=20 2>&1

hr "7. Prometheus CRD selectors (the silent failure)"
echo "  Your resources are labelled:"
kubectl -n "$NS" get servicemonitor,prometheusrule -o jsonpath='    {range .items[*]}{.kind}/{.metadata.name} labels={.metadata.labels}{"\n"}{end}' 2>&1
echo "  Prometheus selects on:"
kubectl -n "$MON_NS" get prometheus -o jsonpath='    ruleSelector={.items[0].spec.ruleSelector}{"\n"}    serviceMonitorSelector={.items[0].spec.serviceMonitorSelector}{"\n"}' 2>&1
echo "  If these do not match, your rules are SILENTLY not loaded."

hr "Next steps"
cat <<'TXT'
  kubectl -n nextfill describe pod -l app=nextfill      # full events
  kubectl -n nextfill logs -l app=nextfill --previous   # crashed container
  kubectl -n nextfill port-forward svc/nextfill 8080:80 # bypasses kube-proxy
  See docs/K8S_EXPLAINED.md §5 for the failure-state table.
TXT
