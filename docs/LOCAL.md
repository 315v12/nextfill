# Running NextFill locally

Get the whole stack working on your laptop before touching AWS. Every problem
is easier to debug without an EC2 instance and a security group in the way.

## Prerequisites

Docker Desktop (or Docker Engine + compose plugin). Nothing else.

## Stage 1 — the exporter alone

Prove the app works before adding Prometheus and Grafana.

```bash
pip install -r requirements.txt
PROVIDER=demo POLL_INTERVAL_SECONDS=30 \
  python -m gunicorn --bind 127.0.0.1:8080 --workers 1 --threads 4 app.main:app
```

Verify in another terminal:

```bash
curl -s localhost:8080/readyz | jq          # ready:true after ~5s
curl -s localhost:8080/api/next-fill | jq   # 5 terminals, lowest cash first
curl -s localhost:8080/metrics | grep '^nextfill_terminal_cash'
```

**If `readyz` says `ready:false`** — read `last_error` in that same response.
That field exists precisely so you never have to guess.

## Stage 2 — the full stack

```bash
docker compose up --build
```

| Service | URL | Check |
|---|---|---|
| Exporter | http://localhost:8080/metrics | `nextfill_*` series present |
| Prometheus | http://localhost:9090/targets | `nextfill` target **UP** |
| Prometheus | http://localhost:9090/rules | 15 rules loaded, no errors |
| Grafana | http://localhost:3000 | "NextFill — ATM Fleet" dashboard |

The demo route drains over time. Leave it running 30–60 minutes and terminals
will cross thresholds on their own — that is the point of the simulation.

## Stage 3 — prove the alerts actually fire

Do not skip this. Alert rules that parse are not alert rules that work.

**Fast path (no waiting):**

```bash
cd tests/prometheus
promtool test rules alert_tests.yml
```

This unit-tests the alert logic against synthetic time series — stale scrapes,
draining cash, a terminal going offline, an empty cassette. It asserts the exact
labels and annotations each alert produces. CI runs it on every PR.

**Live path:** watch http://localhost:9090/alerts. With
`POLL_INTERVAL_SECONDS=60`, `TerminalCashLow` on the demo route fires within an
hour or so.

**Force the important one immediately** — stop the exporter and leave
Prometheus running:

```bash
docker compose stop nextfill
```

`NextFillExporterDown` fires after 5 min, `NextFillScrapeStale` after 30.
This is the failure mode the whole design is organized around; see it happen
once so you trust it.

## Stage 4 — local Kubernetes (optional but recommended)

Validates the manifests before AWS. Any local cluster works — k3d is closest to
the K3s you will run on EC2:

```bash
k3d cluster create nextfill -p "8080:80@loadbalancer"

helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm install prometheus prometheus-community/kube-prometheus-stack \
  -n monitoring --create-namespace

docker build -f docker/Dockerfile -t nextfill:dev .
k3d image import nextfill:dev -c nextfill

kubectl apply -f k8s/namespace.yaml -f k8s/configmap.yaml
kubectl apply -f k8s/deployment.yaml -f k8s/service.yaml
kubectl apply -f k8s/servicemonitor.yaml -f k8s/prometheus-rules.yaml
```

For local use set `image: nextfill:dev` and `imagePullPolicy: Never` in the
deployment, since there is no registry.

Verify:

```bash
kubectl -n nextfill get pods
kubectl -n nextfill port-forward svc/nextfill 8080:80
kubectl -n monitoring port-forward svc/prometheus-kube-prometheus-prometheus 9090
```

Check http://localhost:9090/rules — if your PrometheusRule is missing, the
`release: prometheus` label does not match your Helm release name. That is the
single most common failure here, and it fails **silently**: the rule is simply
never loaded.

```bash
kubectl -n monitoring get prometheus -o jsonpath='{.items[0].spec.ruleSelector}'
```

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `readyz` 503 forever | Provider raising | Read `last_error` in the response |
| Prometheus target DOWN | Wrong hostname | Inside compose it is `nextfill:8080`, not `localhost` |
| No `nextfill_*` series | Exporter never scraped successfully | Check exporter logs first |
| Grafana panels empty | Datasource UID mismatch | Dashboard uses `${DS}`; pick the datasource in the top-left dropdown |
| Rules missing in K8s | `ruleSelector` label mismatch | Match the `release:` label to your Helm release |
| `predict_linear` panel flat | Under 6h of history | Expected — it needs its window to fill |

## Only then: AWS

Once Stage 2 and Stage 3 pass, `terraform apply` is mostly mechanical. Set
`allowed_ssh_cidr` to your own IP first — see the README.
