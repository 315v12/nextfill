# ADR-0004: Ship no processor integrations

**Status:** Accepted · **Date:** 2026-08

## Context

NextFill's purpose is monitoring an ATM fleet, which requires reading data from
a processor's operator portal. The obvious approach is to bundle scrapers for
the major processors.

## Decision

The repository ships only a `demo` provider. Real integrations are
bring-your-own, implemented in `app/providers/local.py`, which is gitignored.

## Rationale

- **Processor agreements vary and are not ours to interpret.** Whether
  automated portal access is permitted is a question between an operator and
  their processor. Bundling a scraper implies an answer this project is not
  positioned to give.
- **Portal HTML leaks identifiers.** Selectors, page structure, and test
  fixtures tend to carry merchant IDs, terminal IDs, and account numbers.
  Keeping integrations out of version control keeps them out of Git history.
- **Scrapers rot on someone else's schedule.** A bundled provider makes this
  project's release cadence hostage to unannounced portal redesigns across
  every processor it claims to support. Broken bundled scrapers are worse than
  no bundled scrapers, because users trust them.
- **The interesting part is not the scraper.** The reusable engineering is the
  metric model, the alerting, the fail-loud contract, and the deployment. The
  parsing is throwaway code specific to one vendor's HTML.

## Consequences

**Accepted:**
- Every operator does integration work before NextFill is useful to them. This
  is a real adoption cost and it is chosen deliberately.
- The `demo` provider is therefore load-bearing: it is the only way a new user
  or a reviewer can evaluate the project without doing that work first. It must
  stay realistic and must never be removed.

**The contract that makes BYO safe:** `BaseProvider.validate()` turns an empty
result into `ProviderError`, so a poorly-written third-party provider fails
loudly rather than reporting an empty route as "nothing needs cash." A provider
author has to work to make it fail silently. See
[docs/PROVIDERS.md](../PROVIDERS.md).
