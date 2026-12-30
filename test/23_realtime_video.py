"""CRFD-55: live cameras default to 20 fps and keep a camera_fps override."""

from __future__ import annotations

import os
import socket
import sys
import threading
import time
import urllib.request
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
os.environ.setdefault("CROWFEED_HEADLESS", "1")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))
sys.path.insert(0, str(ROOT / "test"))

from mocks.camera import MockCamera  # noqa: E402
from mocks.mic import MockMic  # noqa: E402
from pi.usb_camera import UsbCamera  # noqa: E402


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


def read_mjpeg_frames(url: str, count: int, timeout: float = 4.0) -> list[bytes]:
    request = urllib.request.Request(url, method="GET")
    frames = []
    deadline = time.time() + timeout
    with urllib.request.urlopen(request, timeout=timeout) as response:
        buffer = b""
        while len(frames) < count and time.time() < deadline:
            chunk = response.read(4096)
            if not chunk:
                break
            buffer += chunk
            while True:
                start = buffer.find(b"\xff\xd8")
                end = buffer.find(b"\xff\xd9", start + 2) if start >= 0 else -1
                if start < 0 or end < 0:
                    break
                frames.append(buffer[start : end + 2])
                buffer = buffer[end + 2 :]
                if len(frames) >= count:
                    break
    return frames


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    camera = MockCamera(width=80, height=60)
    usb = UsbCamera(width=64, height=48)
    check("mock default fps", camera.fps == 20.0, str(camera.fps))
    check("usb default fps", usb.fps == 20.0, str(usb.fps))
    overridden = MockCamera(config={"camera_fps": 12})
    check("camera_fps override", overridden.fps == 12.0, str(overridden.fps))
    camera.close()
    usb.close()
    overridden.close()

    from werkzeug.serving import make_server
    from live_view.server import create_app, shutdown_app

    port = free_port()
    live = MockCamera(width=80, height=60, camera_id="csi", name="CSI camera")
    app = create_app(camera=live, mic=MockMic(sample_rate=8000, chunk_ms=40))
    server = make_server("127.0.0.1", port, app, threaded=True)
    thread = threading.Thread(target=server.serve_forever, name="fps-test", daemon=True)
    thread.start()
    try:
        wait_health(port)
        started = time.time()
        frames = read_mjpeg_frames(f"http://127.0.0.1:{port}/video", 16, timeout=2.0)
        elapsed = time.time() - started
        check("live frames arrive", len(frames) >= 12, f"got {len(frames)}")
        rate = len(frames) / elapsed if elapsed else 0
        check("live rate near 20 fps", rate >= 10.0, f"rate={rate:.1f} elapsed={elapsed:.2f}")
        check("live frames are JPEG", all(frame[:2] == b"\xff\xd8" for frame in frames))
    finally:
        server.shutdown()
        thread.join(timeout=3.0)
        shutdown_app(app)

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
