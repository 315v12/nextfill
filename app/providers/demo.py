"""Demo provider — simulates a small ATM route with no credentials required.

This is what makes NextFill runnable by anyone the moment they clone it.
Cash draws down over time, terminals occasionally fault, and one machine is
deliberately trending toward empty so alerts actually fire during a demo.
"""
import math
import os
import random
import time
from typing import List

from app.models import Cassette, FaultCode, Terminal, TerminalStatus
from app.providers.base import BaseProvider

_ROUTE = [
    ("TRM-1001", "Corner Market",      "412 Main St, Springfield",  8000, 0.9),
    ("TRM-1002", "Riverside Laundry",  "77 River Rd, Springfield",  5200, 1.6),
    ("TRM-1003", "Eastside Bar & Cue", "1900 East Ave, Shelbyville", 3000, 3.4),
    ("TRM-1004", "Airport Kiosk B",    "Terminal B, Regional Apt",  12000, 1.1),
    ("TRM-1005", "Gas N Go #14",       "5 Highway 9, Ogdenville",    1400, 2.2),
]

_START = time.time()


def _f(key: str, default: float) -> float:
    try:
        return float(os.environ.get(key, default))
    except (TypeError, ValueError):
        return default


class DemoProvider(BaseProvider):
    name = "demo"

    def fetch(self) -> List[Terminal]:
        # DEMO_SPEED compresses time: 60 means one real minute simulates one
        # hour, so a full day of drawdown takes 24 minutes instead of a day.
        # DEMO_START_HOURS begins the simulation partway through, so the very
        # first scrape already shows a realistic mid-route state rather than
        # five identical full machines.
        speed = _f("DEMO_SPEED", 1.0)
        offset = _f("DEMO_START_HOURS", 0.0)
        elapsed_hours = ((time.time() - _START) / 3600.0) * speed + offset
        rng = random.Random(int(time.time() // 300))  # stable for 5 min
        terminals = []

        for tid, name, location, start_cash, drain_rate in _ROUTE:
            # Simulate cash drawing down, with a gentle daily rhythm.
            rhythm = 1.0 + 0.4 * math.sin(elapsed_hours / 4.0)
            drawn = int(start_cash * 0.02 * drain_rate * elapsed_hours * rhythm)
            remaining = max(0, start_cash - drawn)

            notes_20 = remaining // 20
            cassettes = [
                Cassette("CST1", 20, notes_20, capacity=start_cash // 20)
            ]

            faults = []
            status = TerminalStatus.ONLINE

            if notes_20 == 0:
                faults.append(FaultCode.CASSETTE_EMPTY)
                status = TerminalStatus.OUT_OF_SERVICE
            elif cassettes[0].pct_remaining is not None and cassettes[0].pct_remaining < 20:
                faults.append(FaultCode.CASSETTE_LOW)

            if rng.random() < 0.10:
                faults.append(FaultCode.RECEIPT_PAPER_LOW)
            if rng.random() < 0.04:
                faults.append(FaultCode.COMMS_FAILURE)
                status = TerminalStatus.OFFLINE

            terminals.append(
                Terminal(
                    terminal_id=tid,
                    name=name,
                    location=location,
                    status=status,
                    cassettes=cassettes,
                    faults=faults,
                    last_transaction_ts=time.time() - rng.randint(60, 5400),
                )
            )

        return self.validate(terminals)
