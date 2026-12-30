"""CRFD-57: Feed Now plays drop and stays locked for 3 seconds after."""

from __future__ import annotations

import json
import os
import shutil
import socket
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
os.environ.setdefault("CROWFEED_HEADLESS", "1")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

from config import load_config  # noqa: E402
from main import CrowFeedApp  # noqa: E402


def free_port() -> int:
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


def wait_health(port: int, timeout: float = 5.0) -> None:
    deadline = time.time() + timeout
    last_error = None
    url = f"http://127.0.0.1:{port}/health"
    while time.time() < deadline:
        try:
            with urllib.request.urlopen(url, timeout=0.5) as response:
                if response.status == 200:
                    return
        except Exception as exc:
            last_error = exc
            time.sleep(0.05)
    raise RuntimeError(f"Flask live view did not start: {last_error}")


def http_json(url: str, method: str = "GET", payload=None, timeout: float = 5.0):
    data = None if payload is None else json.dumps(payload).encode("utf-8")
    request = urllib.request.Request(url, data=data, method=method)
    if data is not None:
        request.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return response.status, json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        return exc.code, json.loads(exc.read().decode("utf-8"))


def read_events(path: Path) -> list[dict]:
    events = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.strip():
            events.append(json.loads(line))
    return events


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    with tempfile.TemporaryDirectory() as tmp:
        config_path = Path(tmp) / "config.json"
        shutil.copy(ROOT / "config.json", config_path)
        log_path = Path(tmp) / "events.jsonl"
        port = free_port()
        cfg = load_config(config_path)
        cfg.update(
            {
                "backend": "mock",
                "headless": True,
                "spin_ms": 0,
                "flask_host": "127.0.0.1",
                "flask_port": port,
                "log_path": str(log_path),
                "foods": ["peanuts"],
                "starting_stock": 4,
                "feed_lock_s": 3,
            }
        )
        app = CrowFeedApp(cfg, mock=True, enable_flask=True, headless=True, config_path=config_path)
        try:
            app.start()
            wait_health(port)
            base = f"http://127.0.0.1:{port}"
            audio = app.hardware.audio
            before = list(getattr(audio, "last_played", []))
            status, body = http_json(base + "/feed", method="POST", payload={"food": "peanuts"})
            check("first feed ok", status == 200 and body.get("ok") is True, str(body))
            check("drop played", "drop" in getattr(audio, "last_played", [])[len(before) :], str(getattr(audio, "last_played", [])))
            stock_after = app.controller.stock.remaining()["peanuts"]
            status, body = http_json(base + "/feed", method="POST", payload={"food": "peanuts"})
            check("second feed busy", status == 409 and body.get("busy") is True, str(body))
            check("busy does not dispense", app.controller.stock.remaining()["peanuts"] == stock_after)
            time.sleep(3.1)
            status, body = http_json(base + "/feed", method="POST", payload={"food": "peanuts"})
            check("feed after wait", status == 200 and body.get("ok") is True, str(body))
            events = [event for event in read_events(log_path) if event.get("event_type") == "feed_now"]
            check("two successful feed_now logs", len(events) == 2, str(events))
        except Exception as exc:
            failures.append(f"exception: {exc}")
        finally:
            app.close()

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
