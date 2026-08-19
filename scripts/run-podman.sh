#!/usr/bin/env bash
# Run the NextFill demo stack under podman, without compose.
#
# Default MODE=pod: all three containers share one pod (one network namespace),
# so they reach each other on localhost. This avoids creating a custom CNI
# network entirely — podman 3.x writes conflists with cniVersion 1.0.0 that
# older `firewall` CNI plugins reject, producing:
#     Error validating CNI config file ... firewall does not support config version "1.0.0"
#     CNI network "nextfill" not found
#
# MODE=network uses a user-defined network with container-name DNS instead.
# Use it if you are on podman 4+/netavark or Docker.
#
#   bash scripts/run-podman.sh            # start
#   bash scripts/run-podman.sh stop       # tear down
#   bash scripts/run-podman.sh logs       # follow exporter logs
#   bash scripts/run-podman.sh status     # health check
#   MODE=network bash scripts/run-podman.sh
set -uo pipefail

MODE="${MODE:-pod}"
POD=nextfill-pod
NET=nextfill
IMG=nextfill:local
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GEN="$ROOT/.local-run"

DEMO_START_HOURS="${DEMO_START_HOURS:-22}"
DEMO_SPEED="${DEMO_SPEED:-30}"
POLL_INTERVAL_SECONDS="${POLL_INTERVAL_SECONDS:-15}"

PROM_IMG=docker.io/prom/prometheus:v2.53.0
GRAF_IMG=docker.io/grafana/grafana:11.1.0

say()  { printf '\n\033[1m▸ %s\033[0m\n' "$1"; }
fail() { printf '\033[31m  ✗ %s\033[0m\n' "$1"; }

# Run a container and, on failure, show podman's REAL error rather than
# swallowing it. An earlier version redirected stderr to /dev/null and then
# tried `podman logs <name>` on a container that had never been created,
# reporting "no such container" instead of the actual cause.
start_container() {
  local name="$1"; shift
  local err
  if ! err="$(podman run -d --name "$name" "$@" 2>&1 >/dev/null)"; then
    fail "$name failed to start"
    printf '\n  podman said:\n'
    printf '%s\n' "$err" | sed 's/^/    /'
    if podman container exists "$name" 2>/dev/null; then
      printf '\n  container logs:\n'
      podman logs "$name" 2>&1 | tail -20 | sed 's/^/    /'
    fi
    exit 1
  fi
  ok "$name"
}
warn() { printf '\033[33m  ! %s\033[0m\n' "$1"; }
ok()   { printf '\033[32m  ✓ %s\033[0m\n' "$1"; }

teardown() {
  for c in nextfill prometheus grafana; do
    podman rm -f "$c" >/dev/null 2>&1
  done
  podman pod rm -f "$POD"      >/dev/null 2>&1
  podman network rm "$NET"     >/dev/null 2>&1
  # Remove the conflist podman may have left behind after a failed create
  rm -f /etc/cni/net.d/${NET}.conflist 2>/dev/null
}

status() {
  say "Containers"
  podman ps -a --format "  {{.Names}}\t{{.Status}}" 2>/dev/null
  say "Exporter"
  curl -sf localhost:8080/readyz 2>/dev/null && echo || warn "not responding on :8080"
  say "Prometheus target health"
  curl -sf localhost:9090/api/v1/targets 2>/dev/null \
    | grep -o '"health":"[a-z]*"' | sort | uniq -c | sed 's/^/  /' \
    || warn "Prometheus not responding on :9090"
}

case "${1:-up}" in
  stop|down) say "Tearing down"; teardown; ok "done"; exit 0 ;;
  logs)      exec podman logs -f nextfill ;;
  status)    status; exit 0 ;;
esac

cd "$ROOT" || exit 1

say "Cleaning up any previous run"
teardown
ok "clean"

# ---------------------------------------------------------------- configs
# In pod mode the containers share a netns, so they address each other as
# localhost rather than by container name. Generate config accordingly instead
# of editing the committed files.
mkdir -p "$GEN"
if [ "$MODE" = "pod" ]; then
  PROM_TARGET="localhost:8080"
  GRAF_PROM_URL="http://localhost:9090"
else
  PROM_TARGET="nextfill:8080"
  GRAF_PROM_URL="http://prometheus:9090"
fi

cat > "$GEN/prometheus.yml" <<EOF
global:
  scrape_interval: 30s
  evaluation_interval: 30s
rule_files:
  - /etc/prometheus/rules.yml
scrape_configs:
  - job_name: nextfill
    static_configs:
      - targets: ["${PROM_TARGET}"]
EOF

mkdir -p "$GEN/provisioning/datasources" "$GEN/provisioning/dashboards"
cat > "$GEN/provisioning/datasources/prometheus.yml" <<EOF
apiVersion: 1
datasources:
  - name: Prometheus
    type: prometheus
    uid: nextfill-prom
    access: proxy
    url: ${GRAF_PROM_URL}
    isDefault: true
EOF
cp "$ROOT/grafana/provisioning/dashboards/nextfill.yml" "$GEN/provisioning/dashboards/"
ok "generated config for MODE=$MODE"

# Mount options. Podman/Docker expect a SINGLE option field with comma-separated
# flags — "ro,z" — not two colon-separated fields. ":ro:z" is rejected with
# "incorrect volume format". Only add the SELinux relabel flag when SELinux is
# actually enforcing, so the flag never appears where it isn't needed.
if command -v selinuxenabled >/dev/null 2>&1 && selinuxenabled 2>/dev/null; then
  MOUNTOPT="ro,z"
else
  MOUNTOPT="ro"
fi

# Guard: every bind-mount source must exist, or podman fails with a confusing
# statfs error naming the container rather than the missing file.
for f in "$GEN/prometheus.yml" "$ROOT/prometheus/rules.yml" \
         "$GEN/provisioning" "$ROOT/grafana/dashboards"; do
  [ -e "$f" ] || { fail "missing mount source: $f"; exit 1; }
done

say "Pulling base images"
for img in "$PROM_IMG" "$GRAF_IMG"; do
  if podman image exists "$img" 2>/dev/null; then
    ok "$img (cached)"
  else
    echo "  pulling $img ..."
    if ! podman pull "$img"; then
      fail "could not pull $img"
      echo "    Check network/registry access, or pre-pull with:"
      echo "      podman pull $img"
      exit 1
    fi
    ok "$img"
  fi
done

say "Building the exporter image"
if ! podman build -f docker/Dockerfile -t "$IMG" . 2>&1 | tail -2; then
  echo "build failed"; exit 1
fi

# ---------------------------------------------------------------- networking
if [ "$MODE" = "pod" ]; then
  say "Creating pod (shared network namespace — no CNI network needed)"
  if ! podman pod create --name "$POD" \
        -p 8080:8080 -p 9090:9090 -p 3000:3000 >/dev/null 2>&1; then
    echo "  pod create failed. Try: MODE=network bash scripts/run-podman.sh"
    exit 1
  fi
  ok "$POD"
  NETARGS=(--pod "$POD")
  PORTS_EXPORTER=() ; PORTS_PROM=() ; PORTS_GRAF=()
else
  say "Creating network"
  podman network create "$NET" >/dev/null 2>&1
  CONF="/etc/cni/net.d/${NET}.conflist"
  if [ -f "$CONF" ] && grep -q '"cniVersion": *"1.0.0"' "$CONF" 2>/dev/null; then
    warn "patching cniVersion 1.0.0 -> 0.4.0 for older CNI plugins"
    sed -i 's/"cniVersion": *"1.0.0"/"cniVersion": "0.4.0"/' "$CONF"
  fi
  ok "$NET"
  NETARGS=(--network "$NET")
  PORTS_EXPORTER=(-p 8080:8080) ; PORTS_PROM=(-p 9090:9090) ; PORTS_GRAF=(-p 3000:3000)
fi

say "Starting exporter"
start_container nextfill "${NETARGS[@]}" "${PORTS_EXPORTER[@]+"${PORTS_EXPORTER[@]}"}" \
  -e PROVIDER=demo \
  -e POLL_INTERVAL_SECONDS="$POLL_INTERVAL_SECONDS" \
  -e DEMO_START_HOURS="$DEMO_START_HOURS" \
  -e DEMO_SPEED="$DEMO_SPEED" \
  -e LOG_LEVEL=INFO \
  "$IMG"

say "Starting Prometheus"
start_container prometheus "${NETARGS[@]}" "${PORTS_PROM[@]+"${PORTS_PROM[@]}"}" \
  -v "$GEN/prometheus.yml:/etc/prometheus/prometheus.yml:$MOUNTOPT" \
  -v "$ROOT/prometheus/rules.yml:/etc/prometheus/rules.yml:$MOUNTOPT" \
  "$PROM_IMG"

say "Starting Grafana"
start_container grafana "${NETARGS[@]}" "${PORTS_GRAF[@]+"${PORTS_GRAF[@]}"}" \
  -e GF_SECURITY_ADMIN_PASSWORD=admin \
  -e GF_AUTH_ANONYMOUS_ENABLED=true \
  -e GF_AUTH_ANONYMOUS_ORG_ROLE=Admin \
  -v "$GEN/provisioning:/etc/grafana/provisioning:$MOUNTOPT" \
  -v "$ROOT/grafana/dashboards:/var/lib/grafana/dashboards:$MOUNTOPT" \
  "$GRAF_IMG"

say "Waiting for the first scrape"
READY=no
for i in $(seq 1 45); do
  if curl -sf localhost:8080/readyz >/dev/null 2>&1; then READY=yes; ok "ready after ${i}s"; break; fi
  sleep 1
done
[ "$READY" = "no" ] && { warn "exporter never became ready — logs:"; podman logs nextfill 2>&1 | tail -20; }

say "Current fleet"
curl -s localhost:8080/api/next-fill 2>/dev/null | python3 -c '
import json,sys
try: rows = json.load(sys.stdin)
except Exception: print("  (not ready yet)"); sys.exit()
for r in rows:
    f = ",".join(r["faults"]) or "-"
    print(f"  {r[\"terminal_id\"]:10s} {r[\"name\"]:22s} ${r[\"cash_available\"]:>8,.0f}  {r[\"status\"]:15s} {f}")
' 2>/dev/null || curl -s localhost:8080/api/next-fill

cat <<'TXT'

▸ Open
    Grafana      http://localhost:3000     (Dashboards → NextFill → ATM Fleet)
    Alerts       http://localhost:9090/alerts
    Targets      http://localhost:9090/targets     ← should say UP
    Fill order   http://localhost:8080/api/next-fill

▸ Best screenshot — after ~5 min uptime:
    podman stop nextfill      # watch NextFillExporterDown go FIRING
    podman start nextfill

▸ Commands
    bash scripts/run-podman.sh status
    bash scripts/run-podman.sh logs
    bash scripts/run-podman.sh stop
TXT
