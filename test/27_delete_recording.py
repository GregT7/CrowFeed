"""CRFD-64: POST /recordings/delete removes a finished folder."""

from __future__ import annotations

import json
import os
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
sys.path.insert(0, str(ROOT / "test"))

from live_view.server import create_app, shutdown_app  # noqa: E402
from mocks.camera import MockCamera  # noqa: E402
from mocks.mic import MockMic  # noqa: E402


def free_port() -> int:
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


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

    camera = MockCamera(width=160, height=120, fps=10)
    mic = MockMic(sample_rate=16000, chunk_ms=40)
    flask_app = None
    server = None
    thread = None
    with tempfile.TemporaryDirectory() as tmp:
        recordings = Path(tmp) / "recordings"
        recordings.mkdir()
        try:
            import threading

            from werkzeug.serving import make_server

            port = free_port()
            flask_app = create_app(
                camera=camera, mic=mic, recordings_dir=recordings
            )
            server = make_server("127.0.0.1", port, flask_app, threaded=True)
            thread = threading.Thread(
                target=server.serve_forever, name="delete-flask", daemon=True
            )
            thread.start()
            base = f"http://127.0.0.1:{port}"
            wait_health(base)

            status, started = http_json(base + "/recordings/start", method="POST")
            check("start", status == 200, str(started))
            folder = started.get("folder") or started.get("name")
            time.sleep(0.3)
            status, refused = http_json(
                base + "/recordings/delete",
                method="POST",
                payload={"folder": folder},
            )
            check("refuse recording folder", status == 409, str(refused))

            status, stopped = http_json(base + "/recordings/stop", method="POST")
            check("stop", status == 200, str(stopped))
            folder = stopped.get("folder") or folder
            path = recordings / str(folder)
            check("folder exists", path.is_dir(), str(path))
            check("folder has files", any(path.iterdir()), str(list(path.iterdir()) if path.is_dir() else []))

            status, deleted = http_json(
                base + "/recordings/delete",
                method="POST",
                payload={"folder": folder},
            )
            check("delete status", status == 200, str(deleted))
            check("folder removed", not path.exists(), str(path))
            status, listing = http_json(base + "/recordings")
            names = [item.get("name") for item in listing.get("folders") or []]
            check("list empty", folder not in names, str(listing))
        except Exception as exc:
            failures.append(f"exception: {exc}")
        finally:
            if flask_app is not None:
                shutdown_app(flask_app)
            if server is not None:
                server.shutdown()
            camera.close()
            mic.close()

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
