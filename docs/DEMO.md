# Running the demo (and getting screenshots)

## The problem this solves

A fresh `docker compose up` starts every simulated terminal **full**. Nothing is
low, no alerts fire, and the dashboard is five green rows — accurate, and
completely useless as a screenshot. Two environment variables fix that.

| Variable | Default | What it does |
|---|---|---|
| `DEMO_START_HOURS` | `0` | Begin the simulation N hours in, so the first scrape already shows a realistic mid-route state |
| `DEMO_SPEED` | `1` | Time compression. `60` means one real minute simulates one hour |

**Recommended screenshot settings** — starts with a good mix (4 online, 1 low,
1 empty) and keeps evolving fast enough to watch:

```bash
DEMO_START_HOURS=22 DEMO_SPEED=30 POLL_INTERVAL_SECONDS=15 docker compose up --build
```

Measured spread at various offsets:

| `DEMO_START_HOURS` | Online | Low | Empty | Verdict |
|---|---|---|---|---|
| 0 | 5 | 1 | 0 | All full — boring |
| 12 | 5 | 2 | 0 | Warnings only |
| **22** | **4** | **1** | **1** | **Best mix** |
| 26 | 3 | 1 | 2 | Also good — more drama |
| 30 | 2 | 1 | 3 | Too dead |

## Run it

```bash
cd nextfill
DEMO_START_HOURS=22 DEMO_SPEED=30 POLL_INTERVAL_SECONDS=15 docker compose up --build
```

Give it about 60 seconds, then:

| What | Where |
|---|---|
| Grafana dashboard | http://localhost:3000 → Dashboards → NextFill → ATM Fleet |
| Prometheus targets | http://localhost:9090/targets |
| Prometheus alerts | http://localhost:9090/alerts |
| Prometheus rules | http://localhost:9090/rules |
| Raw metrics | http://localhost:8080/metrics |
| Fill priority API | http://localhost:8080/api/next-fill |

Grafana needs no login — anonymous access is enabled for the demo. The
dashboard is auto-provisioned and pre-bound to the Prometheus datasource, so
there is nothing to configure.

## Screenshots worth taking

In rough order of value for a README or portfolio:

**1. The Grafana fleet dashboard.** Wait ~10 minutes so the drawdown timeseries
has a visible slope — a flat line photographs badly. Set the time range to
`Last 1 hour`. This is your hero image.

**2. Prometheus `/alerts` with alerts FIRING.** Red is the point. With the
settings above, `TerminalCassetteEmpty` and `TerminalCashLow` fire within a few
minutes. This is the screenshot that proves the system does something, not just
displays something.

**3. `/api/next-fill` output.** Run it through `jq` in a terminal — the ranked
route list is the actual product:
```bash
curl -s localhost:8080/api/next-fill | jq
```

**4. Prometheus `/rules`** showing all 16 rules loaded and green. Quiet
evidence that the alerting is real and not decorative.

**5. The staleness demo** — the most interesting one, and the one that matches
the story you'd tell about the project:
```bash
docker compose stop nextfill
```
Watch `/alerts`. `NextFillExporterDown` goes PENDING then FIRING at 5 minutes.
Screenshot it firing. This is the "silence must be loud" design made visible.
```bash
docker compose start nextfill      # bring it back
```

**6. Terminal output of the test suite:**
```bash
pytest -q
cd tests/prometheus && promtool test rules alert_tests.yml
```
20 passing tests and green promtool output is strong evidence the alert *logic*
is tested, which almost no portfolio project does.

## Note on the prediction panel

`TerminalPredictedEmpty24h` uses `predict_linear` over a 6-hour range. That
range is **real wall-clock time**, not simulated time — `DEMO_SPEED` changes how
fast values move, not how much history Prometheus has. So the "hours until
empty" panel needs 20–30 real minutes of runtime before it looks meaningful.
Start the stack, go do something else, come back for that one.

## Cleanup

```bash
docker compose down -v
```

## Troubleshooting

| Symptom | Fix |
|---|---|
| Grafana panels say "No data" | Check http://localhost:9090/targets — is `nextfill` UP? |
| Prometheus target DOWN | Inside compose the host is `nextfill:8080`, not `localhost` |
| No alerts ever fire | You are probably at `DEMO_START_HOURS=0`. Set it to 22. |
| Dashboard missing entirely | Check the provisioning mount: `docker compose logs grafana` |
| `env_file` / version errors | Update Docker Desktop; compose v2 is required |
