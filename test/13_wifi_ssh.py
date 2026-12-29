"""US-L10: passworded hotspot mock store and operator-only SSH status."""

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

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))
sys.path.insert(0, str(ROOT / "test"))

TEST_SSID = "CrowFeedTest"
TEST_PASSWORD = "mock-pass-18"
TEST_PUBLIC = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICrowFeedTestPublicKey crowfeed-test"
TEST_PRIVATE = "-----BEGIN TEST KEY-----\nNOT-A-REAL-PRIVATE-KEY\n-----END TEST KEY-----"


def free_port() -> int:
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


def http_json(url: str, payload=None, timeout: float = 5.0):
    data = None
    headers = {}
    method = "GET"
    if payload is not None:
        data = json.dumps(payload).encode("utf-8")
        headers["Content-Type"] = "application/json"
        method = "POST"
    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            body = response.read().decode("utf-8")
            return response.status, json.loads(body), body
    except urllib.error.HTTPError as exc:
        body = exc.read().decode("utf-8")
        parsed = json.loads(body) if body else {}
        return exc.code, parsed, body


def wait_until_up(base: str, timeout: float = 5.0) -> None:
    deadline = time.time() + timeout
    last_error = None
    while time.time() < deadline:
        try:
            status, payload, _body = http_json(base + "/health", timeout=0.5)
            if status == 200 and payload.get("ok"):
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
    tmp = tempfile.TemporaryDirectory()
    hotspot_store = Path(tmp.name) / "hotspot.json"
    ssh_store = Path(tmp.name) / "ssh_access.json"
    os.environ["CROWFEED_HOTSPOT_STORE"] = str(hotspot_store)
    os.environ["CROWFEED_SSH_STORE"] = str(ssh_store)

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    try:
        from werkzeug.serving import make_server

        from mocks.camera import MockCamera
        from mocks.mic import MockMic
        from live_view.server import create_app, shutdown_app
        from network.hotspot import apply_hotspot, public_status
        from network.ssh_access import add_authorized_key, looks_like_private_key

        status = apply_hotspot(TEST_SSID, TEST_PASSWORD, mock=True)
        dumped = json.dumps(status)
        check("mock apply reports ok", status.get("ok") is True, dumped)
        check("mock apply keeps ssid", status.get("ssid") == TEST_SSID, dumped)
        check("mock apply sets password_set", status.get("password_set") is True, dumped)
        check("mock apply does not change radio", status.get("radio_changed") is False, dumped)
        check("status omits password", TEST_PASSWORD not in dumped, "password leaked in status")
        stored = hotspot_store.read_text(encoding="utf-8")
        check("mock store keeps requested ssid", TEST_SSID in stored)
        check("mock store file exists", hotspot_store.is_file())

        try:
            apply_hotspot(TEST_SSID, "short", mock=True)
            check("short password rejected", False)
        except ValueError:
            pass

        check("private key detector", looks_like_private_key(TEST_PRIVATE))
        ssh_status = add_authorized_key(TEST_PUBLIC, mock=True)
        ssh_dump = json.dumps(ssh_status)
        check("public key counted", ssh_status.get("authorized_key_count") == 1, ssh_dump)
        check("ssh status omits private key", TEST_PRIVATE not in ssh_dump)
        try:
            add_authorized_key(TEST_PRIVATE, mock=True)
            check("private key rejected", False)
        except ValueError:
            pass

        port = free_port()
        camera = MockCamera(width=160, height=120, fps=10)
        mic = MockMic(sample_rate=16000, chunk_ms=40)
        app = create_app(camera=camera, mic=mic, mock=True)
        server = make_server("127.0.0.1", port, app, threaded=True)
        thread = threading.Thread(target=server.serve_forever, name="wifi-ssh-test", daemon=True)
        thread.start()
        base = f"http://127.0.0.1:{port}"
        wait_until_up(base)

        code, payload, body = http_json(
            base + "/network/hotspot",
            {"ssid": TEST_SSID, "password": TEST_PASSWORD},
        )
        check("POST /network/hotspot status", code == 200, str(code))
        check("POST /network/hotspot ok", payload.get("ok") is True, body)
        check("POST /network/hotspot hides password", TEST_PASSWORD not in body, "password in response")
        check("POST /network/hotspot mock mode", payload.get("mode") == "mock", body)
        check("POST /network/hotspot radio unchanged", payload.get("radio_changed") is False, body)

        code, payload, body = http_json(base + "/network/hotspot")
        check("GET /network/hotspot status", code == 200, str(code))
        check("GET /network/hotspot ssid", payload.get("ssid") == TEST_SSID, body)
        check("GET /network/hotspot hides password", TEST_PASSWORD not in body, "password in GET")
        check("GET /network/hotspot password_set", payload.get("password_set") is True, body)

        code, payload, body = http_json(
            base + "/network/hotspot",
            {"ssid": TEST_SSID, "password": "tiny"},
        )
        check("short password HTTP 400", code == 400, str(code))
        check("short password error hides secret", TEST_PASSWORD not in body)

        code, payload, body = http_json(base + "/network/ssh")
        check("GET /network/ssh status", code == 200, str(code))
        check("GET /network/ssh mock", payload.get("mode") == "mock", body)
        check("GET /network/ssh leaves sshd", payload.get("sshd_changed") is False, body)

        code, payload, body = http_json(base + "/network/ssh", {"operator_only": True})
        check("POST /network/ssh status", code == 200, str(code))
        check("POST /network/ssh operator_only", payload.get("operator_only") is True, body)
        check("POST /network/ssh mock sshd unchanged", payload.get("sshd_changed") is False, body)

        code, payload, body = http_json(
            base + "/network/ssh",
            {"private_key": TEST_PRIVATE},
        )
        check("POST private key rejected", code == 400, str(code))
        check("private key not echoed", TEST_PRIVATE not in body)

        code, payload, body = http_json(
            base + "/network/ssh/authorized_key",
            {"public_key": TEST_PUBLIC},
        )
        check("POST public key status", code == 200, str(code))
        check("POST public key counted", int(payload.get("authorized_key_count") or 0) >= 1, body)

        code, payload, body = http_json(
            base + "/network/ssh/authorized_key",
            {"public_key": TEST_PRIVATE},
        )
        check("POST private key as public rejected", code == 400, str(code))
        check("rejected private key not echoed", "NOT-A-REAL-PRIVATE-KEY" not in body)

        live = public_status(mock=True)
        check("public_status still hides password", TEST_PASSWORD not in json.dumps(live))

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
        if app is not None:
            try:
                from live_view.server import shutdown_app

                shutdown_app(app)
            except Exception as exc:
                failures.append(f"hub close failed: {exc}")
        tmp.cleanup()
        os.environ.pop("CROWFEED_HOTSPOT_STORE", None)
        os.environ.pop("CROWFEED_SSH_STORE", None)

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
