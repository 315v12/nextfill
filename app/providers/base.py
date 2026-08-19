"""Provider interface. Implement this to add support for a new ATM processor.

Contract:
  * fetch() returns a list of Terminal objects, or raises ProviderError.
  * Providers MUST NOT transmit credentials anywhere except the processor's
    own login endpoint. No telemetry, no third-party calls. See SECURITY.md.
  * Providers MUST raise ProviderError rather than return empty or partial
    data. Silence must look like failure, never like "all terminals are full."
"""
from abc import ABC, abstractmethod
from typing import List

from app.models import Terminal


class ProviderError(Exception):
    """Raised when a provider cannot produce trustworthy data."""


class BaseProvider(ABC):
    name: str = "base"

    def __init__(self, config: dict):
        self.config = config

    @abstractmethod
    def fetch(self) -> List[Terminal]:
        """Return the current state of every terminal on the account."""
        raise NotImplementedError

    def validate(self, terminals: List[Terminal]) -> List[Terminal]:
        """Guard against a partial scrape being reported as good data."""
        if not terminals:
            raise ProviderError(
                f"{self.name}: returned zero terminals — treating as failure, "
                "not as an empty account"
            )
        for t in terminals:
            if not t.terminal_id:
                raise ProviderError(f"{self.name}: terminal missing an id")
        return terminals
