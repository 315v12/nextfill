"""Prometheus metric definitions and the update path.

Naming follows Prometheus convention: <namespace>_<subsystem>_<unit>.
Cash values are exposed in dollars (not cents) because that is how an
operator reasons about a fill.
"""
import time

from prometheus_client import Counter, Gauge, Histogram

from app.models import FaultCode, Terminal, TerminalStatus

NS = "nextfill"

# --- Terminal state -------------------------------------------------------
terminal_cash_available = Gauge(
    f"{NS}_terminal_cash_available_dollars",
    "Cash currently loaded and dispensable in the terminal",
    ["terminal_id", "terminal_name", "location"],
)

terminal_notes_available = Gauge(
    f"{NS}_terminal_notes_available",
    "Total note count remaining across all cassettes",
    ["terminal_id", "terminal_name"],
)

cassette_notes_remaining = Gauge(
    f"{NS}_cassette_notes_remaining",
    "Notes remaining in an individual cassette",
    ["terminal_id", "cassette", "denomination"],
)

cassette_pct_remaining = Gauge(
    f"{NS}_cassette_pct_remaining",
    "Percent of cassette capacity remaining (0-100)",
    ["terminal_id", "cassette"],
)

terminal_up = Gauge(
    f"{NS}_terminal_up",
    "1 if the terminal is online and in service, 0 otherwise",
    ["terminal_id", "terminal_name", "location"],
)

terminal_fault = Gauge(
    f"{NS}_terminal_fault",
    "1 if the named fault is currently active on the terminal",
    ["terminal_id", "terminal_name", "fault"],
)

# --- Scrape health --------------------------------------------------------
# This is the most important metric in the project. Without it, a broken
# scraper looks identical to a route full of healthy, well-stocked machines.
last_scrape_success = Gauge(
    f"{NS}_last_scrape_success_timestamp_seconds",
    "Unix timestamp of the last scrape that returned trustworthy data",
    ["provider"],
)

scrape_duration = Histogram(
    f"{NS}_scrape_duration_seconds",
    "Time taken to complete a provider fetch",
    ["provider"],
)

scrape_errors = Counter(
    f"{NS}_scrape_errors_total",
    "Provider fetch failures",
    ["provider", "reason"],
)

scrapes_total = Counter(
    f"{NS}_scrapes_total",
    "Provider fetch attempts",
    ["provider"],
)

terminal_last_contact = Gauge(
    f"{NS}_terminal_last_contact_timestamp_seconds",
    "Unix timestamp the processor last heard from the terminal. A terminal "
    "can appear 'online' in a portal while not having phoned home for hours.",
    ["terminal_id", "terminal_name"],
)

terminal_hours_since_contact = Gauge(
    f"{NS}_terminal_hours_since_contact",
    "Hours since the processor last heard from the terminal. Exported as an "
    "observation only — it does NOT set terminal status, because a low-traffic "
    "ATM can be silent for days while healthy. Alert on it with a threshold "
    "tuned to your own fleet if you want to.",
    ["terminal_id", "terminal_name"],
)

terminal_info = Gauge(
    f"{NS}_terminal_info",
    "Static terminal metadata as labels; value is always 1",
    ["terminal_id", "terminal_name", "location", "model"],
)

terminals_tracked = Gauge(
    f"{NS}_terminals_tracked",
    "Number of terminals returned by the last successful scrape",
    ["provider"],
)

_ALL_FAULTS = [f.value for f in FaultCode]


def _reset():
    """Clear label sets so a terminal removed from the account stops reporting."""
    for g in (
        terminal_cash_available,
        terminal_notes_available,
        cassette_notes_remaining,
        cassette_pct_remaining,
        terminal_up,
        terminal_fault,
        terminal_last_contact,
        terminal_hours_since_contact,
        terminal_info,
    ):
        g.clear()


def publish(terminals, provider_name: str) -> None:
    """Replace all terminal metrics with the current snapshot."""
    _reset()

    for t in terminals:
        labels = (t.terminal_id, t.name, t.location)

        terminal_cash_available.labels(*labels).set(t.cash_available)
        terminal_notes_available.labels(t.terminal_id, t.name).set(t.notes_available)
        terminal_up.labels(*labels).set(
            1 if t.status == TerminalStatus.ONLINE else 0
        )

        if t.last_contact_ts:
            terminal_last_contact.labels(t.terminal_id, t.name).set(t.last_contact_ts)
            terminal_hours_since_contact.labels(t.terminal_id, t.name).set(
                (time.time() - t.last_contact_ts) / 3600.0
            )

        terminal_info.labels(
            t.terminal_id, t.name, t.location, t.model or "unknown"
        ).set(1)

        for c in t.cassettes:
            cassette_notes_remaining.labels(
                t.terminal_id, c.name, str(c.denomination)
            ).set(c.notes_remaining)
            if c.pct_remaining is not None:
                cassette_pct_remaining.labels(t.terminal_id, c.name).set(c.pct_remaining)

        # Emit every fault code, active or not, so alert rules can rely on the
        # series existing rather than on absence-of-metric.
        active = {f.value for f in t.faults}
        for fault in _ALL_FAULTS:
            terminal_fault.labels(t.terminal_id, t.name, fault).set(
                1 if fault in active else 0
            )

    terminals_tracked.labels(provider_name).set(len(terminals))
