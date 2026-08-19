from prometheus_client import generate_latest

from app import metrics
from app.models import Cassette, FaultCode, Terminal, TerminalStatus


def test_publish_emits_expected_series():
    t = Terminal(
        terminal_id="T9", name="Nine", location="Nowhere",
        status=TerminalStatus.ONLINE,
        cassettes=[Cassette("CST1", 20, 25, capacity=100)],
        faults=[FaultCode.CASSETTE_LOW],
    )
    metrics.publish([t], "demo")
    out = generate_latest().decode()

    assert 'nextfill_terminal_cash_available_dollars{location="Nowhere"' in out
    assert 'nextfill_cassette_pct_remaining{cassette="CST1",terminal_id="T9"} 25.0' in out
    assert 'fault="cassette_low",terminal_id="T9",terminal_name="Nine"} 1.0' in out
    # Inactive faults still emit a 0 so alert rules can rely on the series.
    assert 'fault="vault_open",terminal_id="T9",terminal_name="Nine"} 0.0' in out


def test_removed_terminal_stops_reporting():
    a = Terminal(terminal_id="A", name="A", location="L",
                 cassettes=[Cassette("CST1", 20, 10)])
    b = Terminal(terminal_id="B", name="B", location="L",
                 cassettes=[Cassette("CST1", 20, 10)])
    metrics.publish([a, b], "demo")
    assert 'terminal_id="B"' in generate_latest().decode()

    metrics.publish([a], "demo")
    assert 'terminal_id="B"' not in generate_latest().decode()
