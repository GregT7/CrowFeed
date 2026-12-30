"""CRFD-58: GET /session reports session number, time, and Feed Now totals."""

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
                "column_stop_gap_ms": 0,
                "result_hold_ms": 0,
                "start_ms": 0,
                "end_ms": 0,
                "roll_count_step_ms": 0,
                "roll_count_hold_ms": 0,
                "flask_host": "127.0.0.1",
                "flask_port": port,
                "log_path": str(log_path),
                "feed_lock_s": 0,
            }
        )
        app = CrowFeedApp(cfg, mock=True, enable_flask=True, headless=True, config_path=config_path)
        try:
            app.start()
            wait_health(port)
            base = f"http://127.0.0.1:{port}"
            status, session = http_json(base + "/session")
            check("session status", status == 200, str(session))
            check("session number present", session.get("session_number", 0) >= 1, str(session))
            check("session time present", session.get("session_seconds") is not None, str(session))
            check("session started present", bool(session.get("session_started")), str(session))

            status, body = http_json(base + "/feed", method="POST", payload={"food": "peanuts"})
            check("feed peanuts", status == 200 and body.get("ok") is True, str(body))
            status, body = http_json(base + "/feed", method="POST", payload={"food": "grapes"})
            check("feed grapes", status == 200 and body.get("ok") is True, str(body))

            status, session = http_json(base + "/session")
            foods = session.get("feed_now_by_food") or {}
            check("feed now total", session.get("feed_now_total") == 2, str(session))
            check("peanuts count", foods.get("peanuts") == 1, str(foods))
            check("grapes count", foods.get("grapes") == 1, str(foods))
            check("session number still set", session.get("session_number", 0) >= 1, str(session))
            check("session time still set", float(session.get("session_seconds") or 0) >= 0, str(session))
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
