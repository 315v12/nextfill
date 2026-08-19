# Writing a provider

NextFill ships no data-source integrations ([ADR-0004](adr/0004-no-bundled-providers.md)).
You write one for your own processor.

## The contract

```python
from app.models import Cassette, Terminal, TerminalStatus, FaultCode
from app.providers.base import BaseProvider, ProviderError


class MyProvider(BaseProvider):
    name = "local"

    def fetch(self) -> list[Terminal]:
        ...
        return self.validate(terminals)   # required
```

Save it as `app/providers/local.py`. It is gitignored and auto-discovered at
startup. Run with `PROVIDER=local`.

## Rules

1. **Call `self.validate()` before returning.** It converts an empty result
   into `ProviderError`. Skipping it is the single change that can make
   NextFill dangerous — a silent parse failure would report your entire route
   as needing no attention.
2. **Raise on auth failure.** Many portals return HTTP 200 with the login page
   when credentials are wrong. Assert on a post-login marker, not the status
   code.
3. **Raise when the layout changes.** A selector matching zero rows is an
   error, not an empty fleet.
4. **Do not retry auth failures on the poll interval.** Portals commonly lock
   an account after a few bad attempts — a scraper polling every five minutes
   will lock you out of your own machines. Set a flag on auth failure and
   refuse to retry until the process restarts.
5. **Never log request bodies, cookies, or headers.**
6. **Read only.** NextFill never needs permission to dispense, transfer, or
   change settings. Use a read-only sub-account if your processor offers one.
7. **Partial success is failure.** If one terminal of five fails to parse,
   raise rather than returning four — a dropped terminal is invisible on the
   dashboard, which is exactly the failure mode this project exists to prevent.

## Mapping

| Portal concept | NextFill field |
|---|---|
| Terminal/ATM ID | `Terminal.terminal_id` |
| Machine nickname | `Terminal.name` |
| Site address | `Terminal.location` |
| Cassette bin | `Cassette(name, denomination, notes_remaining, capacity)` |
| Single balance figure | `Terminal.reported_balance` |
| Error/status code | `Terminal.faults` — map to `FaultCode` |
| In service? | `Terminal.status` |

**On cassettes vs. balance:** if your portal reports per-cassette note counts,
use `cassettes`. If it only gives a dollar figure, set `reported_balance` and
leave cassettes empty — do **not** fabricate a note count by dividing by an
assumed denomination, which is wrong on any mixed-denomination machine.

**On unmapped errors:** an error string you didn't map should still produce a
fault, logged as a warning. Silently discarding an unrecognised error is the
same class of bug as returning an empty fleet.

## Practical notes for scraping

Many operator portals are ASP.NET WebForms. If yours is:

- Every page carries `__VIEWSTATE`, `__VIEWSTATEGENERATOR`, and
  `__EVENTVALIDATION` hidden fields. A POST missing any of them is rejected —
  you must round-trip the form, not construct requests from scratch.
- Controls are often `__doPostBack` targets rather than plain links or submits.
  Selecting from a dropdown may mean POSTing the whole form with
  `__EVENTTARGET` set to that control's name.
- Third-party widget libraries frequently load their options over AJAX, so
  there is no `<select>` in the HTML at all. These usually keep selection state
  in a hidden `_ClientState` JSON field that must be set alongside the visible
  input.
- Field names are framework-generated and can change between releases.
  **Discover them from the page** rather than hardcoding.

## Testing without credentials

Save a page from your portal, **scrub every real identifier** — terminal IDs,
site names, addresses, account and merchant numbers, balances — and commit it
as a fixture:

```
tests/fixtures/local/status.html      # happy path
tests/fixtures/local/login.html       # auth failure — must raise
```

Then assert the parse. This is how a portal redesign gets caught in CI instead
of at 6am next to an empty machine.

## Before you scrape at all

Check whether your processor offers an API or a daily settlement file. It is
more stable, unambiguous under your agreement, and usually less work than
parsing HTML.
