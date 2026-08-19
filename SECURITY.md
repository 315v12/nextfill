# Security Policy

NextFill handles credentials to systems that control physical cash. Please
read this before deploying or contributing.

## Reporting a vulnerability

Open a [private security advisory](https://github.com/315v12/nextfill/security/advisories/new).
**Do not open a public issue for a security bug.** Expect an initial response
within 72 hours.

## Architectural guarantees

These are enforced properties of the codebase, not aspirations. A pull request
that breaks any of them will be rejected.

1. **Credentials never leave your infrastructure.** Providers authenticate only
   against their own processor's endpoint. There is no telemetry, no analytics,
   no phone-home, and no hosted NextFill service to send anything to.
2. **No credentials on disk in the repo.** `.env`, `secret.yaml`, and
   `*.tfvars` are gitignored, and CI fails any PR that tries to commit them.
3. **No credentials in logs.** Providers must never log request bodies,
   cookies, or authorization headers.
4. **Failure is loud.** A provider that cannot produce trustworthy data raises
   `ProviderError`. It never returns empty or partial results, because
   "no terminals need cash" and "the scraper is broken" must not look alike.

## Deploying safely

- **Do not expose the dashboard to the internet.** The Terraform defaults deny
  all inbound traffic except from `127.0.0.1/32` deliberately — you must
  consciously set your own IP. Reach Grafana and Prometheus over an SSH tunnel.
- **Use a read-only portal account** if your processor supports sub-users.
  NextFill only ever reads; it never needs permission to move money, change
  settings, or dispense.
- **Prefer `kubectl create secret`** over committing a Secret manifest, so the
  credential stays out of your shell history and off disk.
- **Rotate the portal password** if the host is ever compromised, shared, or
  decommissioned.

## Your processor agreement

Automated access to an operator portal may be restricted by your processor's
terms of service. You are responsible for confirming that you are permitted to
use NextFill against your account. If your processor offers an official API or
settlement file feed, prefer it — it is more stable than scraping and avoids
the question entirely. Contributions adding official API providers are
especially welcome.
