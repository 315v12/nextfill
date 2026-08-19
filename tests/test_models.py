from app.models import Cassette, Terminal


def test_cash_available_sums_cassettes():
    t = Terminal(
        terminal_id="T1", name="Test", location="Here",
        cassettes=[Cassette("CST1", 20, 100), Cassette("CST2", 50, 40)],
    )
    assert t.cash_available == 2000 + 2000
    assert t.notes_available == 140


def test_pct_remaining_none_without_capacity():
    assert Cassette("CST1", 20, 50).pct_remaining is None
    assert Cassette("CST1", 20, 50, capacity=200).pct_remaining == 25.0
