"""CRFD-77: multi-feed, audio sources, health tests, and quit during a wait."""

from __future__ import annotations

import json
import os
import socket
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
os.environ.setdefault("CROWFEED_HEADLESS", "1")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

from config import default_config  # noqa: E402
from main import CrowFeedApp  # noqa: E402
from slot_game.round import RoundController  # noqa: E402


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


def http_json(url: str, method: str = "GET", payload=None, timeout: float = 20.0):
    data = None if payload is None else json.dumps(payload).encode("utf-8")
    request = urllib.request.Request(url, data=data, method=method)
    if data is not None:
        request.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return response.status, json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        return exc.code, json.loads(exc.read().decode("utf-8"))


def http_bytes(url: str, timeout: float = 5.0) -> bytes:
    with urllib.request.urlopen(url, timeout=timeout) as response:
        return response.read(256)


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    stopped = {"flag": False}
    ctrl = RoundController({"spin_ms": 0, "lock_during_sound": False})
    ctrl.should_stop = lambda: stopped["flag"]
    started = time.monotonic()
    threading.Timer(0.05, lambda: stopped.update(flag=True)).start()
    ctrl._wait_and_poll(2000)
    check("wait stops when asked", time.monotonic() - started < 0.6, str(time.monotonic() - started))

    with tempfile.TemporaryDirectory() as tmp:
        port = free_port()
        cfg = default_config()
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
                "log_path": str(Path(tmp) / "events.jsonl"),
                "feed_lock_s": 0,
            }
        )
        app = CrowFeedApp(cfg, mock=True, enable_flask=True, headless=True)
        try:
            app.start()
            wait_health(port)
            base = f"http://127.0.0.1:{port}"
            before = dict(app.controller.stock.remaining())
            status, body = http_json(
                base + "/feed",
                method="POST",
                payload={"foods": ["peanuts", "grapes"], "counts": {"peanuts": 2, "grapes": 1}},
            )
            check("multi feed status", status == 200, str(body))
            check("multi feed ok", body.get("ok") is True, str(body))
            after = app.controller.stock.remaining()
            check("two peanuts dropped", after["peanuts"] == before["peanuts"] - 2, str(after))
            check("one grape dropped", after["grapes"] == before["grapes"] - 1, str(after))

            mic = http_bytes(base + "/audio?source=mic")
            game = http_bytes(base + "/audio?source=game")
            both = http_bytes(base + "/audio?source=both")
            check("mic audio", mic[:4] == b"CFAD", str(mic[:8]))
            check("game audio", game[:4] == b"CFAD", str(game[:8]))
            check("both audio", both[:4] == b"CFAD", str(both[:8]))

            status, mic_test = http_json(base + "/health/test", method="POST", payload={"part": "mic"})
            check("mic test", status == 200 and mic_test.get("ok") is True, str(mic_test))
            check("mic clip", bool(mic_test.get("wav_b64")), str(mic_test.keys()))

            status, speaker = http_json(base + "/health/test", method="POST", payload={"part": "speaker"})
            check("speaker test", status == 200 and speaker.get("ok") is True, str(speaker))

            status, pi = http_json(base + "/health/test", method="POST", payload={"part": "pi"})
            check("pi test", status == 200 and pi.get("ok") is True, str(pi))

            status, button = http_json(base + "/health/test", method="POST", payload={"part": "button"})
            check("button test", status == 200 and button.get("ok") is True, str(button))

            status, camera = http_json(base + "/health/test", method="POST", payload={"part": "camera"})
            check("camera test", status == 200 and camera.get("ok") is True, str(camera))

            status, display = http_json(base + "/health/test", method="POST", payload={"part": "display"})
            check("display test", status == 200 and display.get("pin"), str(display))

            nudges = app.hardware.servo.nudges
            status, servo = http_json(base + "/health/test", method="POST", payload={"part": "servo"})
            check("servo test", status == 200 and servo.get("ok") is True, str(servo))
            check("servo nudged", app.hardware.servo.nudges == nudges + 1, str(app.hardware.servo.nudges))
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
