import pytest

from app.models import Terminal
from app.providers import get_provider
from app.providers.base import BaseProvider, ProviderError


def test_demo_provider_returns_terminals():
    terminals = get_provider("demo", {}).fetch()
    assert len(terminals) == 5
    assert all(t.terminal_id and t.name and t.location for t in terminals)


def test_unknown_provider_raises():
    with pytest.raises(ProviderError):
        get_provider("nope", {})


class _EmptyProvider(BaseProvider):
    name = "empty"

    def fetch(self):
        return self.validate([])


def test_empty_result_is_an_error_not_an_empty_route():
    """The core safety property: a broken scrape must not read as 'all full'."""
    with pytest.raises(ProviderError):
        _EmptyProvider({}).fetch()


class _NoIdProvider(BaseProvider):
    name = "noid"

    def fetch(self):
        return self.validate([Terminal(terminal_id="", name="x", location="y")])


def test_missing_terminal_id_is_rejected():
    with pytest.raises(ProviderError):
        _NoIdProvider({}).fetch()
