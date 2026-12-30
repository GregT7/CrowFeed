"""TP/live-view bench: Flask mock camera and mic endpoints."""

from __future__ import annotations

import json
import socket
import sys
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))


def free_port() -> int:
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


def http_get(url: str, timeout: float = 5.0):
    request = urllib.request.Request(url, method="GET")
    return urllib.request.urlopen(request, timeout=timeout)


def read_some(response, nbytes: int, timeout: float = 5.0) -> bytes:
    deadline = time.time() + timeout
    chunks = []
    remaining = nbytes
    while remaining > 0 and time.time() < deadline:
        piece = response.read(remaining)
        if not piece:
            break
        chunks.append(piece)
        remaining -= len(piece)
    return b"".join(chunks)


def wait_until_up(base: str, timeout: float = 5.0) -> None:
    deadline = time.time() + timeout
    last_error = None
    while time.time() < deadline:
        try:
            with http_get(base + "/health", timeout=0.5) as response:
                if response.status == 200:
                    return
        except Exception as exc:
            last_error = exc
            time.sleep(0.05)
    raise RuntimeError(f"server did not start: {last_error}")


def main() -> int:
    failures = []
    server = None
    thread = None
    app = None
    hub_closed = False

    try:
        from mocks.camera import MockCamera
        from mocks.mic import MockMic
        from live_view.server import create_app, make_live_server, shutdown_app

        port = free_port()
        camera = MockCamera(width=160, height=120, fps=10)
        mic = MockMic(sample_rate=16000, chunk_ms=40)
        app = create_app(camera=camera, mic=mic)
        bind_started = time.time()
        server = make_live_server("127.0.0.1", port, app)
        if time.time() - bind_started > 5:
            failures.append(f"live server bind took {time.time() - bind_started:.1f}s")
        thread = threading.Thread(target=server.serve_forever, name="flask-test", daemon=True)
        thread.start()

        base = f"http://127.0.0.1:{port}"
        wait_until_up(base)

        with http_get(base + "/") as response:
            html = response.read().decode("utf-8", errors="replace")
            if response.status != 200:
                failures.append(f"GET / status {response.status}")
            lowered = html.lower()
            has_video = ("<video" in lowered) or ('id="video"' in lowered) or ("/video" in lowered)
            has_audio = ("<audio" in lowered) or ('id="audio"' in lowered) or ("/audio" in lowered)
            if not has_video:
                failures.append("GET / HTML missing video element or equivalent")
            if not has_audio:
                failures.append("GET / HTML missing audio element or equivalent")

        with http_get(base + "/video", timeout=5.0) as response:
            content_type = response.headers.get("Content-Type", "")
            body = read_some(response, 4096, timeout=5.0)
            if response.status != 200:
                failures.append(f"GET /video status {response.status}")
            if "multipart" not in content_type.lower():
                failures.append(f"GET /video content type {content_type!r}")
            if b"\xff\xd8" not in body:
                failures.append("GET /video did not yield JPEG bytes")
            if b"--" not in body:
                failures.append("GET /video did not yield multipart boundaries")

        with http_get(base + "/audio", timeout=5.0) as response:
            body = read_some(response, 1024, timeout=5.0)
            if response.status != 200:
                failures.append(f"GET /audio status {response.status}")
            if len(body) < 32:
                failures.append("GET /audio did not yield audio bytes")

        with http_get(base + "/health") as response:
            payload = json.loads(response.read().decode("utf-8"))
            if response.status != 200:
                failures.append(f"GET /health status {response.status}")
            if not payload.get("ok"):
                failures.append(f"GET /health payload {payload!r}")

        with http_get(base + "/sync") as response:
            payload = json.loads(response.read().decode("utf-8"))
            if response.status != 200:
                failures.append(f"GET /sync status {response.status}")
            if not payload.get("ok"):
                failures.append(f"GET /sync payload {payload!r}")

        with http_get(base + "/cameras") as response:
            payload = json.loads(response.read().decode("utf-8"))
            cameras = payload.get("cameras") or []
            if response.status != 200:
                failures.append(f"GET /cameras status {response.status}")
            if not payload.get("ok"):
                failures.append(f"GET /cameras payload {payload!r}")
            if not cameras:
                failures.append("GET /cameras listed no cameras")
            camera_id = cameras[0].get("id") if cameras else ""
            if camera_id:
                with http_get(base + f"/video?camera={camera_id}", timeout=5.0) as video_response:
                    body = read_some(video_response, 4096, timeout=5.0)
                    if video_response.status != 200:
                        failures.append(f"GET /video?camera={camera_id} status {video_response.status}")
                    if b"\xff\xd8" not in body:
                        failures.append(f"GET /video?camera={camera_id} did not yield JPEG bytes")

        try:
            http_get(base + "/video?camera=missing", timeout=5.0)
            failures.append("GET /video?camera=missing should return 404")
        except urllib.error.HTTPError as exc:
            if exc.code != 404:
                failures.append(f"GET /video?camera=missing status {exc.code}")

    except Exception as exc:
        failures.append(f"exception: {exc}")
    finally:
        if server is not None:
            try:
                server.shutdown()
            except Exception as exc:
                failures.append(f"server shutdown failed: {exc}")
        if thread is not None:
            thread.join(timeout=3.0)
            if thread.is_alive():
                failures.append("server thread did not stop")
        if app is not None:
            try:
                from live_view.server import shutdown_app

                shutdown_app(app)
                hub_closed = True
            except Exception as exc:
                failures.append(f"hub close failed: {exc}")
        if app is not None and not hub_closed:
            failures.append("live hub was not closed")

    extra_server = None
    extra_thread = None
    extra_app = None
    extra_closed = False
    try:
        from mocks.camera import MockCamera
        from mocks.mic import MockMic
        from live_view.server import create_app, make_live_server, shutdown_app

        extra_port = free_port()
        extra_cameras = [
            MockCamera(width=160, height=120, fps=10, camera_id="csi", name="CSI camera"),
            MockCamera(
                width=160,
                height=120,
                fps=10,
                camera_id="usb",
                name="USB camera",
                fill=(70, 140, 210),
                background=(22, 18, 32),
                shape="rectangle",
            ),
        ]
        extra_mic = MockMic(sample_rate=16000, chunk_ms=40)
        extra_app = create_app(cameras=extra_cameras, mic=extra_mic)
        extra_server = make_live_server("127.0.0.1", extra_port, extra_app)
        extra_thread = threading.Thread(
            target=extra_server.serve_forever, name="flask-cameras-test", daemon=True
        )
        extra_thread.start()
        extra_base = f"http://127.0.0.1:{extra_port}"
        wait_until_up(extra_base)

        with http_get(extra_base + "/cameras") as response:
            payload = json.loads(response.read().decode("utf-8"))
            ids = [item.get("id") for item in (payload.get("cameras") or [])]
            if ids != ["csi", "usb"]:
                failures.append(f"GET /cameras ids {ids!r}")

        for camera_id in ("csi", "usb"):
            with http_get(extra_base + f"/video?camera={camera_id}", timeout=5.0) as response:
                body = read_some(response, 4096, timeout=5.0)
                if response.status != 200:
                    failures.append(f"GET /video?camera={camera_id} status {response.status}")
                if b"\xff\xd8" not in body:
                    failures.append(f"GET /video?camera={camera_id} did not yield JPEG bytes")

        with http_get(extra_base + "/video", timeout=5.0) as response:
            body = read_some(response, 4096, timeout=5.0)
            if response.status != 200 or b"\xff\xd8" not in body:
                failures.append("GET /video default camera failed")
    except Exception as exc:
        failures.append(f"multi-camera exception: {exc}")
    finally:
        if extra_server is not None:
            try:
                extra_server.shutdown()
            except Exception as exc:
                failures.append(f"multi-camera server shutdown failed: {exc}")
        if extra_thread is not None:
            extra_thread.join(timeout=3.0)
        if extra_app is not None:
            try:
                from live_view.server import shutdown_app

                shutdown_app(extra_app)
                extra_closed = True
            except Exception as exc:
                failures.append(f"multi-camera hub close failed: {exc}")
        if extra_app is not None and not extra_closed:
            failures.append("multi-camera live hub was not closed")

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1

    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
