"""Provider registry.

A provider fetches the current state of an ATM fleet and maps it into the
Terminal model. Only `demo` ships with this project — see ADR-0004 for why no
processor integrations are bundled.

To add your own: create `app/providers/local.py` (gitignored, auto-discovered
at startup), subclass BaseProvider, and run with PROVIDER=local.
See docs/PROVIDERS.md for the contract.
"""
import importlib
import logging

from app.providers.base import BaseProvider, ProviderError
from app.providers.demo import DemoProvider

log = logging.getLogger("nextfill.providers")

REGISTRY = {DemoProvider.name: DemoProvider}


def _try_load_local():
    """Load an operator's uncommitted app/providers/local.py if present."""
    try:
        mod = importlib.import_module("app.providers.local")
    except ModuleNotFoundError:
        return
    for attr in dir(mod):
        obj = getattr(mod, attr)
        if isinstance(obj, type) and issubclass(obj, BaseProvider) and obj is not BaseProvider:
            REGISTRY[obj.name] = obj
            log.info("loaded local provider: %s", obj.name)


_try_load_local()


def get_provider(name: str, config: dict) -> BaseProvider:
    if name not in REGISTRY:
        raise ProviderError(
            f"unknown provider '{name}'. Available: {', '.join(sorted(REGISTRY))}. "
            "Bring your own — see docs/PROVIDERS.md"
        )
    return REGISTRY[name](config)


__all__ = ["BaseProvider", "ProviderError", "get_provider", "REGISTRY"]
