"""NextFill — ATM fleet monitoring API and Prometheus exporter."""
import logging
import threading
import time

from flask import Flask, jsonify
from prometheus_client import CONTENT_TYPE_LATEST, generate_latest

from app import metrics
from app.config import Config
from app.providers import ProviderError, get_provider

logging.basicConfig(
    level=getattr(logging, Config.LOG_LEVEL, logging.INFO),
    format="%(asctime)s %(levelname)s %(name)s %(message)s",
)
log = logging.getLogger("nextfill")

app = Flask(__name__)

_state = {"terminals": [], "last_success": None, "last_error": None}
_lock = threading.Lock()


def poll_once() -> None:
    provider = get_provider(Config.PROVIDER, {})
    metrics.scrapes_total.labels(provider.name).inc()
    started = time.time()
    try:
        with metrics.scrape_duration.labels(provider.name).time():
            terminals = provider.fetch()
    except ProviderError as e:
        metrics.scrape_errors.labels(provider.name, "provider_error").inc()
        with _lock:
            _state["last_error"] = str(e)
        log.error("scrape failed: %s", e)
        return
    except Exception as e:  # network, parse, anything unexpected
        metrics.scrape_errors.labels(provider.name, type(e).__name__).inc()
        with _lock:
            _state["last_error"] = f"{type(e).__name__}: {e}"
        log.exception("scrape crashed")
        return

    metrics.publish(terminals, provider.name)
    metrics.last_scrape_success.labels(provider.name).set(time.time())
    with _lock:
        _state["terminals"] = terminals
        _state["last_success"] = time.time()
        _state["last_error"] = None
    log.info(
        "scraped %d terminals in %.2fs via %s",
        len(terminals), time.time() - started, provider.name,
    )


def poll_loop() -> None:
    while True:
        poll_once()
        time.sleep(Config.POLL_INTERVAL_SECONDS)


@app.route("/metrics")
def prometheus_metrics():
    return generate_latest(), 200, {"Content-Type": CONTENT_TYPE_LATEST}


@app.route("/healthz")
def healthz():
    """Liveness only — always 200 if the process is up."""
    return jsonify(status="ok"), 200


@app.route("/readyz")
def readyz():
    """Readiness — 503 until at least one trustworthy scrape has landed."""
    with _lock:
        ok = _state["last_success"] is not None
        return (
            jsonify(
                ready=ok,
                last_success=_state["last_success"],
                last_error=_state["last_error"],
            ),
            200 if ok else 503,
        )


@app.route("/api/terminals")
def api_terminals():
    with _lock:
        return jsonify(
            provider=Config.PROVIDER,
            last_success=_state["last_success"],
            last_error=_state["last_error"],
            count=len(_state["terminals"]),
            terminals=[t.to_dict() for t in _state["terminals"]],
        )


@app.route("/api/next-fill")
def api_next_fill():
    """The namesake endpoint: terminals ranked by how urgently they need cash."""
    with _lock:
        ranked = sorted(_state["terminals"], key=lambda t: t.cash_available)
        return jsonify(
            [
                {
                    "terminal_id": t.terminal_id,
                    "name": t.name,
                    "location": t.location,
                    "cash_available": t.cash_available,
                    "status": t.status.value,
                    "faults": [f.value for f in t.faults],
                }
                for t in ranked
            ]
        )


def start_background_poller() -> None:
    threading.Thread(target=poll_loop, daemon=True, name="poller").start()


start_background_poller()

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=Config.PORT)
