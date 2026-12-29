"""Recording folders: start, stop, list, rename, fetch, preview, playback, and export."""

from __future__ import annotations

import io
import json
import os
import socket
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import wave
import zipfile
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
os.environ.setdefault("CROWFEED_HEADLESS", "1")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))
sys.path.insert(0, str(ROOT / "test"))


def free_port() -> int:
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


def http_get(url: str, timeout: float = 5.0):
    request = urllib.request.Request(url, method="GET")
    return urllib.request.urlopen(request, timeout=timeout)


def http_post(url: str, payload=None, timeout: float = 5.0):
    data = None if payload is None else json.dumps(payload).encode("utf-8")
    headers = {"Content-Type": "application/json"} if payload is not None else {}
    request = urllib.request.Request(url, data=data, headers=headers, method="POST")
    return urllib.request.urlopen(request, timeout=timeout)


def read_json(response) -> dict:
    return json.loads(response.read().decode("utf-8"))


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


def expect_http_error(url: str, method: str, payload, status: int, failures: list, label: str) -> None:
    try:
        if method == "POST":
            http_post(url, payload)
        else:
            http_get(url)
        failures.append(f"{label}: expected HTTP {status}")
    except urllib.error.HTTPError as exc:
        if exc.code != status:
            failures.append(f"{label}: status {exc.code}, expected {status}")


def read_mjpeg_frame(response) -> bytes:
    length = None
    while True:
        line = response.readline()
        if not line:
            raise RuntimeError("stream ended")
        if line.lower().startswith(b"content-length:"):
            length = int(line.split(b":", 1)[1])
        if length is not None and line in (b"\r\n", b"\n"):
            return response.read(length)


def wait_for(predicate, timeout: float = 5.0) -> bool:
    deadline = time.time() + timeout
    while time.time() < deadline:
        if predicate():
            return True
        time.sleep(0.05)
    return predicate()


def check_display_stream(base: str, app, display, failures: list) -> None:
    from live_view.recorder import jpeg_size

    hub = app.config["CROWFEED_HUB"]
    with http_get(base + "/cameras") as response:
        payload = read_json(response)
    views = payload.get("cameras") or []
    if {"id": "display", "name": "Game Display"} not in views:
        failures.append(f"GET /cameras missing display: {payload!r}")
    if payload.get("main") != hub.default_camera_id or payload.get("main") == "display":
        failures.append(f"GET /cameras main {payload.get('main')!r}")

    original = display.snapshot_jpeg
    calls = []

    def counted():
        calls.append(time.time())
        return original()

    def broken():
        calls.append(time.time())
        raise RuntimeError("display capture failed")

    display.snapshot_jpeg = counted
    try:
        time.sleep(0.3)
        if calls:
            failures.append("display captured with no viewer or recording")

        with http_get(base + "/video?camera=display") as response:
            content_type = response.headers.get("Content-Type", "")
            if "multipart/x-mixed-replace; boundary=crowfeedframe" not in content_type:
                failures.append(f"display content type {content_type!r}")
            frames = [read_mjpeg_frame(response) for _ in range(3)]
            if any(frame[:2] != b"\xff\xd8" for frame in frames):
                failures.append("display stream did not yield JPEG bytes")
            elif jpeg_size(frames[0]) != (320, 240):
                failures.append(f"display frame size {jpeg_size(frames[0])!r}")

            display.snapshot_jpeg = broken
            failed_at = len(calls)
            if not wait_for(lambda: len(calls) > failed_at):
                failures.append("display capture stopped")
            if read_mjpeg_frame(response)[:2] != b"\xff\xd8":
                failures.append("display stream stopped after a capture failure")
            if hub.stopped():
                failures.append("display failure stopped the camera hub")
            display.snapshot_jpeg = counted

        if not wait_for(lambda: not hub.display_watched()):
            failures.append("display viewer was not released")
        time.sleep(0.2)
        settled = len(calls)
        time.sleep(0.3)
        if len(calls) != settled:
            failures.append("display capture continued after the viewer left")
    finally:
        display.snapshot_jpeg = original

    with http_get(base + "/video") as response:
        frame = read_mjpeg_frame(response)
    if jpeg_size(frame) != (160, 120):
        failures.append(f"default video size {jpeg_size(frame)!r}")


def main() -> int:
    failures = []
    server = None
    thread = None
    app = None
    display = None
    audio = None

    try:
        from werkzeug.serving import make_server

        from mocks.audio import MockAudio
        from mocks.camera import MockCamera
        from mocks.display import MockDisplay
        from mocks.mic import MockMic
        from live_view.server import create_app, shutdown_app

        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            recordings_dir = tmp_path / "recordings"
            log_path = tmp_path / "events.jsonl"
            log_path.write_text('{"event_type":"session_start"}\n', encoding="utf-8")

            port = free_port()
            camera = MockCamera(width=160, height=120, fps=10)
            mic = MockMic(sample_rate=16000, chunk_ms=40)
            display = MockDisplay({"headless": True, "display_width": 320, "display_height": 240}, headless=True)
            audio = MockAudio({"mute": False})
            display.show_idle(
                [["peanuts", "grapes", "mealworms"], ["blueberries", "peanuts", "grapes"], ["mealworms", "blueberries", "peanuts"]],
                {"peanuts": 5, "blueberries": 5, "grapes": 5, "mealworms": 5},
                False,
            )
            app = create_app(
                camera=camera,
                mic=mic,
                recordings_dir=recordings_dir,
                log_path=log_path,
                display=display,
                audio=audio,
            )
            server = make_server("127.0.0.1", port, app, threaded=True)
            thread = threading.Thread(target=server.serve_forever, name="record-test", daemon=True)
            thread.start()

            base = f"http://127.0.0.1:{port}"
            wait_until_up(base)

            with http_get(base + "/") as response:
                html = response.read().decode("utf-8", errors="replace")
                if response.status != 200:
                    failures.append(f"GET / status {response.status}")
                if 'id="record"' not in html:
                    failures.append("live view HTML missing the record button")
            with http_get(base + "/health") as response:
                payload = read_json(response)
                if not payload.get("ok"):
                    failures.append(f"GET /health payload {payload!r}")
            with http_get(base + "/sync") as response:
                payload = read_json(response)
                if not payload.get("ok"):
                    failures.append(f"GET /sync payload {payload!r}")

            with http_get(base + "/recordings") as response:
                listing = read_json(response)
                if listing.get("recording"):
                    failures.append("list started as recording")
                if listing.get("folders"):
                    failures.append(f"list was not empty: {listing!r}")

            check_display_stream(base, app, display, failures)

            expect_http_error(base + "/recordings/stop", "POST", None, 409, failures, "stop while idle")

            with http_post(base + "/recordings/start") as response:
                started = read_json(response)
                if response.status != 200 or not started.get("recording"):
                    failures.append(f"start payload {started!r}")
                folder = started.get("folder")
            if not folder:
                failures.append("start did not return a folder")
                folder = "missing"

            expect_http_error(base + "/recordings/start", "POST", None, 409, failures, "start while recording")

            audio.play("start")
            time.sleep(0.6)

            with http_post(base + "/recordings/stop") as response:
                stopped = read_json(response)
                if response.status != 200 or stopped.get("recording"):
                    failures.append(f"stop payload {stopped!r}")
                folder = stopped.get("folder") or folder

            if folder != "Recording 1":
                failures.append(f"first recording name {folder!r}")
            if not (recordings_dir / ".counter").is_file():
                failures.append("recording counter was not saved")
            folder_url = urllib.parse.quote(folder)

            session = recordings_dir / folder
            meta_path = session / "recording.json"
            if not session.is_dir():
                failures.append(f"missing folder {session}")
            if not meta_path.is_file():
                failures.append("missing recording.json")
                meta = {}
            else:
                meta = json.loads(meta_path.read_text(encoding="utf-8"))
                for key in ("created", "updated", "main_still"):
                    if not meta.get(key):
                        failures.append(f"recording.json missing {key}")
                if meta.get("recording"):
                    failures.append("recording.json still marked recording")

            camera_path = session / "camera.avi"
            mic_path = session / "mic.wav"
            logs_path = session / "logs.jsonl"
            still_path = session / str(meta.get("main_still") or "still.jpg")
            if not camera_path.is_file() or camera_path.stat().st_size < 16:
                failures.append("camera.avi missing or empty")
            else:
                header = camera_path.read_bytes()[:12]
                if header[:4] != b"RIFF" or header[8:12] != b"AVI ":
                    failures.append(f"camera.avi header {header!r}")
            if not mic_path.is_file() or mic_path.stat().st_size < 44:
                failures.append("mic.wav missing or empty")
            else:
                header = mic_path.read_bytes()[:12]
                if header[:4] != b"RIFF" or header[8:12] != b"WAVE":
                    failures.append(f"mic.wav header {header!r}")
            if not logs_path.is_file() or "session_start" not in logs_path.read_text(encoding="utf-8"):
                failures.append("logs.jsonl missing the snapshot")
            if not still_path.is_file() or still_path.read_bytes()[:2] != b"\xff\xd8":
                failures.append("main still is not a JPEG")

            speaker_path = session / "speaker.wav"
            speaker_cues_path = session / "speaker.jsonl"
            screen_path = session / "screen.avi"
            screen_still_path = session / "screen.jpg"
            if not speaker_path.is_file() or speaker_path.stat().st_size < 44:
                failures.append("speaker.wav missing or empty")
            else:
                header = speaker_path.read_bytes()[:12]
                if header[:4] != b"RIFF" or header[8:12] != b"WAVE":
                    failures.append(f"speaker.wav header {header!r}")
                with wave.open(str(speaker_path), "rb") as handle:
                    frames = handle.readframes(handle.getnframes())
                    if handle.getframerate() <= 0 or handle.getnframes() <= 0:
                        failures.append("speaker.wav has no timeline")
                    if frames == b"\x00" * len(frames):
                        failures.append("speaker.wav is silent after a cue")
            if not speaker_cues_path.is_file():
                failures.append("speaker.jsonl missing")
            else:
                cue_lines = [json.loads(line) for line in speaker_cues_path.read_text(encoding="utf-8").splitlines() if line.strip()]
                if not cue_lines or cue_lines[0].get("cue") != "start":
                    failures.append(f"speaker.jsonl cues {cue_lines!r}")
                elif "timestamp" not in cue_lines[0] or "offset" not in cue_lines[0]:
                    failures.append(f"speaker.jsonl missing timestamps {cue_lines[0]!r}")
            if not screen_path.is_file() or screen_path.stat().st_size < 16:
                failures.append("screen.avi missing or empty")
            else:
                header = screen_path.read_bytes()[:12]
                if header[:4] != b"RIFF" or header[8:12] != b"AVI ":
                    failures.append(f"screen.avi header {header!r}")
            if not screen_still_path.is_file() or screen_still_path.read_bytes()[:2] != b"\xff\xd8":
                failures.append("screen.jpg is not a JPEG")
            if meta.get("gaps"):
                failures.append(f"gaps still listed: {meta.get('gaps')!r}")
            for key in ("video_start", "audio_start", "speaker_start", "screen_start"):
                if not meta.get(key):
                    failures.append(f"recording.json missing {key}")

            with http_get(base + "/recordings") as response:
                listing = read_json(response)
                names = [item.get("name") for item in listing.get("folders") or []]
                if folder not in names:
                    failures.append(f"list missing {folder}: {listing!r}")
                if listing.get("recording"):
                    failures.append("list still recording after stop")

            with http_get(base + f"/recordings/{folder_url}/preview") as response:
                preview = response.read()
                if response.status != 200 or preview[:2] != b"\xff\xd8":
                    failures.append("folder preview was not a JPEG")

            with http_get(base + f"/recordings/{folder_url}/files/camera.avi/preview") as response:
                preview = response.read()
                if preview[:2] != b"\xff\xd8":
                    failures.append("video preview was not a JPEG")

            with http_get(base + f"/recordings/{folder_url}/files/screen.avi/preview") as response:
                preview = response.read()
                if preview[:2] != b"\xff\xd8":
                    failures.append("screen preview was not a JPEG")

            expect_http_error(
                base + f"/recordings/{folder_url}/files/mic.wav/preview",
                "GET",
                None,
                404,
                failures,
                "audio preview",
            )

            with http_get(base + f"/recordings/{folder_url}/files/mic.wav") as response:
                body = response.read()
                if body[:4] != b"RIFF":
                    failures.append("fetch mic.wav did not return WAV bytes")

            with http_get(base + f"/recordings/{folder_url}/files/recording.json") as response:
                fetched = read_json(response)
                if fetched.get("created") != meta.get("created"):
                    failures.append("fetch recording.json mismatch")

            with http_post(
                base + "/recordings/rename_file",
                {"folder": folder, "file": "mic.wav", "name": "room.wav"},
            ) as response:
                renamed = read_json(response)
                if renamed.get("file") != "room.wav":
                    failures.append(f"rename file payload {renamed!r}")
            if not (session / "room.wav").is_file() or (session / "mic.wav").exists():
                failures.append("mic.wav was not renamed to room.wav")

            with http_post(
                base + "/recordings/rename",
                {"folder": folder, "name": "morning_session"},
            ) as response:
                renamed = read_json(response)
                if renamed.get("folder") != "morning_session":
                    failures.append(f"rename folder payload {renamed!r}")
            if not (recordings_dir / "morning_session").is_dir() or session.exists():
                failures.append("folder was not renamed to morning_session")

            expect_http_error(
                base + "/recordings/rename",
                "POST",
                {"folder": "morning_session", "name": "../escape"},
                400,
                failures,
                "rename path traversal",
            )
            expect_http_error(
                base + "/recordings/morning_session/files/../recording.json",
                "GET",
                None,
                404,
                failures,
                "fetch path traversal",
            )

            with http_get(base + "/recordings") as response:
                listing = read_json(response)
                names = [item.get("name") for item in listing.get("folders") or []]
                if names != ["morning_session"]:
                    failures.append(f"list after rename {names!r}")
                files = {
                    item.get("name")
                    for item in (listing.get("folders") or [{}])[0].get("files") or []
                }
                if "room.wav" not in files:
                    failures.append(f"renamed file missing from list {files!r}")

            with http_get(base + "/recordings/morning_session/playback") as response:
                playback = read_json(response)
                if not playback.get("ok") or not playback.get("has_video"):
                    failures.append(f"playback info {playback!r}")
                if playback.get("mic") != "room.wav":
                    failures.append(f"playback missed renamed mic {playback!r}")
                if int(playback.get("frame_count") or 0) < 1:
                    failures.append(f"playback had no frames {playback!r}")
                if not playback.get("has_audio"):
                    failures.append("playback missing mic audio")

            with http_get(base + "/recordings/morning_session/playback/frame/0") as response:
                frame = response.read()
                if response.status != 200 or frame[:2] != b"\xff\xd8":
                    failures.append("playback frame 0 was not a JPEG")

            expect_http_error(
                base + "/recordings/morning_session/playback/frame/9999",
                "GET",
                None,
                404,
                failures,
                "playback missing frame",
            )

            with http_get(base + "/recordings/morning_session/playback/audio") as response:
                wav = response.read()
                if wav[:4] != b"RIFF" or wav[8:12] != b"WAVE":
                    failures.append("playback audio was not a WAV")

            with http_get(base + "/recordings/morning_session/playback/video", timeout=8.0) as response:
                chunk = response.read(256)
                if b"crowfeedframe" not in chunk and b"image/jpeg" not in chunk:
                    failures.append(f"playback video header {chunk[:80]!r}")

            expect_http_error(
                base + "/recordings/export",
                "POST",
                {"folder": "morning_session", "sources": []},
                400,
                failures,
                "export with no sources",
            )
            expect_http_error(
                base + "/recordings/export",
                "POST",
                {"folder": "morning_session", "sources": ["speaker"]},
                400,
                failures,
                "export unknown source",
            )

            with http_post(
                base + "/recordings/export",
                {"folder": "morning_session", "sources": ["camera", "mic"]},
            ) as response:
                exported = read_json(response)
                if exported.get("file") != "combined.zip":
                    failures.append(f"export payload {exported!r}")
                if exported.get("sources") != ["camera", "mic"]:
                    failures.append(f"export sources {exported!r}")

            with http_get(base + "/recordings/morning_session/export") as response:
                blob = response.read()
                if blob[:2] != b"PK":
                    failures.append("combined export was not a zip")
                else:
                    with zipfile.ZipFile(io.BytesIO(blob)) as archive:
                        names = set(archive.namelist())
                        if "camera.avi" not in names or "room.wav" not in names:
                            failures.append(f"combined zip names {names!r}")
                        if "logs.jsonl" in names:
                            failures.append("combined zip included logs that were not chosen")

            with http_post(
                base + "/recordings/export",
                {"folder": "morning_session", "sources": ["camera", "mic", "logs"]},
            ) as response:
                exported = read_json(response)
                if set(exported.get("sources") or []) != {"camera", "mic", "logs"}:
                    failures.append(f"full export sources {exported!r}")

            with http_get(base + "/recordings/morning_session/files/combined.zip") as response:
                blob = response.read()
                if blob[:2] != b"PK":
                    failures.append("fetch combined.zip did not return zip bytes")

            with http_get(base + "/recordings") as response:
                listing = read_json(response)
                files = {
                    item.get("name")
                    for item in (listing.get("folders") or [{}])[0].get("files") or []
                }
                if "combined.zip" not in files:
                    failures.append(f"export missing from list {files!r}")
                if "camera.avi" not in files or "room.wav" not in files:
                    failures.append(f"original files missing after export {files!r}")

            from live_view.recorder import Recorder, jpeg_size

            if still_path.is_file() and jpeg_size(still_path.read_bytes()) != (160, 120):
                failures.append("recording did not use the main camera")

            restarted = Recorder(recordings_dir)
            second = restarted.start()["folder"]
            restarted.stop()
            if second != "Recording 2":
                failures.append(f"second recording name {second!r}")
            (recordings_dir / "Recording 3").mkdir()
            fourth = restarted.start()["folder"]
            restarted.stop()
            if fourth != "Recording 4":
                failures.append(f"recording did not skip an existing folder: {fourth!r}")
            names = [item["name"] for item in restarted.list_recordings()["folders"]]
            if ".counter" in names or "morning_session" not in names:
                failures.append(f"recording list {names!r}")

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
            except Exception as exc:
                failures.append(f"hub close failed: {exc}")
        if display is not None:
            try:
                display.close()
            except Exception:
                pass
        if audio is not None:
            try:
                audio.close()
            except Exception:
                pass

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1

    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
