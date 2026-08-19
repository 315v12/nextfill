"""Core domain models. Provider-agnostic — every provider maps into these."""
from dataclasses import dataclass, field
from enum import Enum
from typing import List, Optional


class TerminalStatus(str, Enum):
    ONLINE = "online"
    OFFLINE = "offline"
    OUT_OF_SERVICE = "out_of_service"
    UNKNOWN = "unknown"


class FaultCode(str, Enum):
    """Common ATM fault conditions worth alerting on."""
    CASSETTE_LOW = "cassette_low"
    CASSETTE_EMPTY = "cassette_empty"
    DISPENSER_JAM = "dispenser_jam"
    CARD_READER_FAULT = "card_reader_fault"
    RECEIPT_PAPER_LOW = "receipt_paper_low"
    RECEIPT_PAPER_OUT = "receipt_paper_out"
    COMMS_FAILURE = "comms_failure"
    VAULT_OPEN = "vault_open"
    POWER_FAILURE = "power_failure"


@dataclass
class Cassette:
    """A physical cash cassette inside a terminal."""
    name: str
    denomination: int
    notes_remaining: int
    capacity: Optional[int] = None

    @property
    def value_remaining(self) -> int:
        return self.denomination * self.notes_remaining

    @property
    def pct_remaining(self) -> Optional[float]:
        if not self.capacity:
            return None
        return round(100.0 * self.notes_remaining / self.capacity, 2)


@dataclass
class Terminal:
    """A single ATM.

    Two ways to report cash, because processors differ:
      * `cassettes` — per-bin note counts. Richer; enables per-cassette alerts.
      * `reported_balance` — a single dollar figure the portal gives you.

    Prefer cassettes when available. When only a balance is exposed, set
    `reported_balance` and leave cassettes empty rather than fabricating a
    note count from an assumed denomination — an invented $20-only breakdown
    is wrong on any machine loaded with mixed denominations.
    """
    terminal_id: str
    name: str
    location: str
    status: TerminalStatus = TerminalStatus.UNKNOWN
    cassettes: List[Cassette] = field(default_factory=list)
    faults: List[FaultCode] = field(default_factory=list)
    last_transaction_ts: Optional[float] = None
    reported_balance: Optional[float] = None
    last_contact_ts: Optional[float] = None
    model: Optional[str] = None

    @property
    def cash_available(self) -> float:
        if self.cassettes:
            return sum(c.value_remaining for c in self.cassettes)
        return self.reported_balance or 0.0

    @property
    def balance_is_estimated(self) -> bool:
        """True when cash comes from a portal balance, not counted notes."""
        return not self.cassettes and self.reported_balance is not None

    @property
    def notes_available(self) -> int:
        return sum(c.notes_remaining for c in self.cassettes)

    def to_dict(self) -> dict:
        return {
            "terminal_id": self.terminal_id,
            "name": self.name,
            "location": self.location,
            "status": self.status.value,
            "cash_available": self.cash_available,
            "notes_available": self.notes_available,
            "balance_is_estimated": self.balance_is_estimated,
            "last_contact_ts": self.last_contact_ts,
            "model": self.model,
            "faults": [f.value for f in self.faults],
            "cassettes": [
                {
                    "name": c.name,
                    "denomination": c.denomination,
                    "notes_remaining": c.notes_remaining,
                    "capacity": c.capacity,
                    "value_remaining": c.value_remaining,
                    "pct_remaining": c.pct_remaining,
                }
                for c in self.cassettes
            ],
        }
