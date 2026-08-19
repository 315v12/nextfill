# Contributing to NextFill

## Scope

NextFill deliberately ships **no processor integrations**
([ADR-0004](docs/adr/0004-no-bundled-providers.md)). Please do not open a PR
adding a scraper for a specific processor — it will be declined, not because
the work is bad but because bundled scrapers rot on a vendor's schedule and
their fixtures tend to carry account identifiers.

Write your integration in `app/providers/local.py`, which is gitignored and
auto-discovered. See [docs/PROVIDERS.md](docs/PROVIDERS.md).

## What *is* wanted

- **Improvements to the provider contract** that make bring-your-own
  integrations harder to get wrong
- **Alert rules and runbooks** for fault conditions not yet covered
- **Grafana panels** — route maps, fill-history heatmaps, per-location revenue
- **Alertmanager receiver examples** (Telegram, SMS, PagerDuty)
- **Helm chart** to replace the raw manifests
- **A synthetic load provider** emitting N terminals, so the scaling ceiling in
  [ARCHITECTURE.md](docs/ARCHITECTURE.md) can be measured rather than reasoned
- Anything from the **known gaps** list in
  [WELL-ARCHITECTED.md](docs/WELL-ARCHITECTED.md)

## Rules for provider-layer changes

- **Fail loudly.** Never let an empty or partial result look like a healthy
  route. `self.validate()` is not optional.
- **Never log secrets.** No request bodies, cookies, or auth headers.
- **Every new alert needs a runbook.** CI enforces `runbook_url` and checks the
  file exists.

## Development

```bash
pip install -r requirements.txt
PROVIDER=demo python -m gunicorn --bind 127.0.0.1:8080 --workers 1 --threads 4 app.main:app
```

Or the full stack with Prometheus and Grafana:

```bash
docker compose up --build
```

Run tests with `pytest`. CI runs the tests plus a secret scan on every PR.

## Pull requests

Small and focused. One provider or one feature per PR. Describe what you
tested — for a provider, say which processor and roughly how many terminals,
without pasting real account data into the PR.

By contributing you agree your work is licensed under the MIT License.
