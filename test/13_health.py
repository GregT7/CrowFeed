"""Per-part health endpoint: GET /health stays the live-view probe."""

from __future__ import annotations

import json
import os
import socket
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
os.environ.setdefault("CROWFEED_HEADLESS", "1")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))
sys.path.insert(0, str(ROOT / "test"))

from config import default_config  # noqa: E402
from live_view.parts import PARTS  # noqa: E402
from live_view.server import create_app, make_live_server, shutdown_app  # noqa: E402
from main import CrowFeedApp  # noqa: E402
from mocks.camera import MockCamera  # noqa: E402
from mocks.mic import MockMic  # noqa: E402


def free_port() -> int:
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


def http_json(url: str, timeout: float = 5.0):
    with urllib.request.urlopen(url, timeout=timeout) as response:
        payload = json.loads(response.read().decode("utf-8"))
        return response.status, payload


def wait_health(base: str, timeout: float = 5.0) -> None:
    deadline = time.time() + timeout
    last_error = None
    while time.time() < deadline:
        try:
            status, payload = http_json(base + "/health", timeout=0.5)
            if status == 200 and payload.get("ok"):
                return
        except Exception as exc:
            last_error = exc
            time.sleep(0.05)
    raise RuntimeError(f"server did not start: {last_error}")


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    with tempfile.TemporaryDirectory() as tmp:
        port = free_port()
        cfg = default_config()
        cfg.update(
            {
                "backend": "mock",
                "headless": True,
                "lock_during_sound": False,
                "start_ms": 20,
                "end_ms": 20,
                "roll_count_step_ms": 1,
                "roll_count_hold_ms": 1,
                "flask_host": "127.0.0.1",
                "flask_port": port,
                "log_path": str(Path(tmp) / "events.jsonl"),
            }
        )
        app = CrowFeedApp(cfg, mock=True, enable_flask=True, headless=True)
        try:
            app.start()
            base = f"http://127.0.0.1:{port}"
            wait_health(base)

            status, health = http_json(base + "/health")
            check("GET /health status", status == 200, str(status))
            check("GET /health shape", health == {"ok": True, "status": "ok"}, str(health))

            status, report = http_json(base + "/health/parts")
            check("GET /health/parts status", status == 200, str(status))
            check("parts report ok", report.get("ok") is True, str(report))
            parts = report.get("parts")
            check("parts is a list", isinstance(parts, list), str(report))
            names = [item.get("name") for item in parts] if isinstance(parts, list) else []
            check("all MVP parts", names == list(PARTS), str(names))
            if isinstance(parts, list):
                for item in parts:
                    check(
                        f"{item.get('name')} fields",
                        set(item) >= {"name", "ok", "detail"},
                        str(item),
                    )
                    check(f"{item.get('name')} ok", item.get("ok") is True, str(item))
                    check(
                        f"{item.get('name')} detail",
                        isinstance(item.get("detail"), str) and item.get("detail"),
                        str(item),
                    )

            before = list(app.hardware.servo.dispenses)
            http_json(base + "/health/parts")
            check(
                "health check does not dump the servo",
                app.hardware.servo.dispenses == before,
                str(app.hardware.servo.dispenses),
            )
            check(
                "servo still works after the check",
                app.hardware.servo.dispense("peanuts") is True,
            )
        finally:
            app.close()

    camera = MockCamera(width=160, height=120, fps=10)
    mic = MockMic(sample_rate=16000, chunk_ms=40)
    flask_app = None
    server = None
    thread = None
    try:
        import threading

        from live_view.server import make_live_server

        port = free_port()
        flask_app = create_app(camera=camera, mic=mic)
        server = make_live_server("127.0.0.1", port, flask_app)
        thread = threading.Thread(target=server.serve_forever, name="health-flask", daemon=True)
        thread.start()
        base = f"http://127.0.0.1:{port}"
        wait_health(base)
        status, health = http_json(base + "/health")
        check("camera-only /health", status == 200 and health.get("status") == "ok", str(health))
        status, report = http_json(base + "/health/parts")
        check("camera-only /health/parts status", status == 200, str(status))
        by_name = {item["name"]: item for item in report.get("parts", [])}
        check("camera-only camera ok", by_name.get("camera", {}).get("ok") is True, str(by_name.get("camera")))
        check("camera-only mic ok", by_name.get("mic", {}).get("ok") is True, str(by_name.get("mic")))
        for name in ("display", "speaker", "button", "servo"):
            item = by_name.get(name, {})
            check(f"camera-only {name} missing", item.get("ok") is False, str(item))
            check(f"camera-only {name} detail", "not attached" in str(item.get("detail", "")), str(item))
    except Exception as exc:
        failures.append(f"camera-only server: {exc}")
    finally:
        if server is not None:
            try:
                server.shutdown()
            except Exception as exc:
                failures.append(f"server shutdown failed: {exc}")
        if thread is not None:
            thread.join(timeout=3.0)
        if flask_app is not None:
            try:
                shutdown_app(flask_app)
            except Exception as exc:
                failures.append(f"hub close failed: {exc}")

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
