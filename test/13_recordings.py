"""Recording folders: start, stop, list, rename, fetch, preview, and playback."""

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


def check_extra_cameras_and_files(root: Path, failures: list) -> None:
    from mocks.camera import MockCamera
    from mocks.mic import MockMic
    from live_view.recorder import Recorder, RecordingError, jpeg_size, read_avi_frame
    from live_view.server import create_app, shutdown_app
    from pi.usb_camera import UsbCamera

    recordings = root / "multi"
    app = create_app(
        cameras=[
            MockCamera(width=160, height=120, fps=10),
            UsbCamera(width=96, height=72, fps=10),
            MockCamera(width=80, height=60, fps=10, camera_id="Side View", name="Side View"),
        ],
        mic=MockMic(sample_rate=16000, chunk_ms=40),
        recordings_dir=recordings,
        log_path=root / "multi.jsonl",
    )
    client = app.test_client()
    try:
        folder = client.post("/recordings/start").get_json()["folder"]
        time.sleep(0.5)
        client.post("/recordings/stop")
        session = recordings / folder
        meta = json.loads((session / "recording.json").read_text(encoding="utf-8"))
        files = meta.get("files") or {}
        for key, size in (("usb_camera", (96, 72)), ("side_view_camera", (80, 60))):
            video, still = session / f"{key}.avi", session / f"{key}_still.jpg"
            if files.get(key) != video.name or files.get(f"{key}_still") != still.name:
                failures.append(f"{key} missing from files map {files!r}")
                continue
            if not video.is_file() or jpeg_size(read_avi_frame(video, 0)) != size:
                failures.append(f"{video.name} did not record its own camera")
            if not still.is_file() or jpeg_size(still.read_bytes()) != size:
                failures.append(f"{still.name} did not come from its own camera")
            with client.get(f"/recordings/{folder}/files/{video.name}/preview") as response:
                if jpeg_size(response.data) != size:
                    failures.append(f"{video.name} preview used another camera")
            info = client.get(f"/recordings/{folder}/playback?file={video.name}").get_json()
            if info.get("camera") != video.name or (info.get("width"), info.get("height")) != size:
                failures.append(f"{video.name} playback info {info!r}")
            if info.get("has_audio") or info.get("mic"):
                failures.append(f"{video.name} playback attached sound {info!r}")
            frame = client.get(f"/recordings/{folder}/playback/frame/0?file={video.name}").data
            if jpeg_size(frame) != size:
                failures.append(f"{video.name} playback frame used another camera")
            with client.get(f"/recordings/{folder}/playback/frames?file={video.name}") as response:
                if response.data[8:12] != b"AVI ":
                    failures.append(f"{video.name} frames were not an AVI")

        main_info = client.get(f"/recordings/{folder}/playback").get_json()
        if main_info.get("camera") != "main_camera.avi":
            failures.append(f"default playback used {main_info.get('camera')!r}")
        audio = client.get(f"/recordings/{folder}/playback?file=microphone.wav").get_json()
        if audio.get("has_video") or not audio.get("has_audio") or audio.get("mic") != "microphone.wav":
            failures.append(f"audio playback info {audio!r}")
        with client.get(f"/recordings/{folder}/playback/audio?file=microphone.wav") as response:
            if response.data[:4] != b"RIFF":
                failures.append("audio file playback was not a WAV")
        for query, status in (("recording.json", 400), ("missing.avi", 404), ("../x.avi", 400)):
            reply = client.get(f"/recordings/{folder}/playback?file={query}")
            if reply.status_code != status:
                failures.append(f"playback of {query} status {reply.status_code}")

        for view, video, still in (
            ("usb", "usb_camera.avi", "usb_camera_still.jpg"),
            ("display", "main_camera.avi", "main_camera_still.jpg"),
        ):
            chosen = client.post("/recordings/start", json={"default_view": view}).get_json()["folder"]
            time.sleep(0.4)
            client.post("/recordings/stop")
            saved = json.loads((recordings / chosen / "recording.json").read_text(encoding="utf-8"))
            if saved.get("default_view") != view or saved.get("main_still") != still:
                failures.append(f"default view {view} saved {saved!r}")
            info = client.get(f"/recordings/{chosen}/playback").get_json()
            if info.get("camera") != video or not info.get("has_audio") or info.get("mic") != "microphone.wav":
                failures.append(f"default view {view} playback {info!r}")
            recorder = app.config["CROWFEED_RECORDER"]
            if recorder.preview_path(chosen).name != still:
                failures.append(f"default view {view} preview")
            if recorder.preview_path(chosen, "main_camera.avi").name != "main_camera_still.jpg":
                failures.append(f"default view {view} changed the main camera preview")

        (session / "main_camera.avi").unlink()
        (session / "combined.mp4").write_bytes(b"x")
        recorder = app.config["CROWFEED_RECORDER"]
        for candidate in (meta, {}):
            found = recorder._source_files(session, candidate)
            if "camera" in found:
                failures.append(f"another video was taken for the main camera: {found!r}")
    finally:
        shutdown_app(app)

    legacy_root = root / "legacy"
    legacy = legacy_root / "old"
    legacy.mkdir(parents=True)
    for old, new in (
        ("camera.avi", "usb_camera.avi"),
        ("still.jpg", "usb_camera_still.jpg"),
        ("mic.wav", "microphone.wav"),
        ("logs.jsonl", "machine_logs.jsonl"),
        ("screen.avi", "usb_camera.avi"),
        ("screen.jpg", "side_view_camera_still.jpg"),
    ):
        (legacy / old).write_bytes((session / new).read_bytes())
    recorder = Recorder(legacy_root)
    try:
        info = recorder.playback_info("old")
        if (info["camera"], info["mic"], info["logs"]) != ("camera.avi", "mic.wav", "logs.jsonl"):
            failures.append(f"legacy playback {info!r}")
        listed = recorder.list_recordings()["folders"][0]
        if listed["sources"] != ["camera", "screen", "mic"] or listed["main_still"] != "still.jpg":
            failures.append(f"legacy listing {listed!r}")
        if recorder.preview_path("old").name != "still.jpg":
            failures.append("legacy preview missed still.jpg")
        if recorder.preview_path("old", "screen.avi").name != "screen.jpg":
            failures.append("legacy screen preview missed screen.jpg")
        recorder.rename_file("old", "camera.avi", "front.avi")
        if recorder.playback_info("old")["camera"] != "front.avi":
            failures.append("renamed legacy camera was lost")
    except RecordingError as exc:
        failures.append(f"legacy recording failed: {exc}")
    finally:
        recorder.close()


def main() -> int:
    failures = []
    server = None
    thread = None
    app = None
    display = None
    audio = None

    try:
        from mocks.audio import MockAudio
        from mocks.camera import MockCamera
        from mocks.display import MockDisplay
        from mocks.mic import MockMic
        from live_view.server import create_app, make_live_server, shutdown_app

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
            server = make_live_server("127.0.0.1", port, app)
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

            camera_path = session / "main_camera.avi"
            mic_path = session / "microphone.wav"
            logs_path = session / "machine_logs.jsonl"
            still_path = session / str(meta.get("main_still") or "main_camera_still.jpg")
            if not camera_path.is_file() or camera_path.stat().st_size < 16:
                failures.append("main_camera.avi missing or empty")
            else:
                header = camera_path.read_bytes()[:12]
                if header[:4] != b"RIFF" or header[8:12] != b"AVI ":
                    failures.append(f"main_camera.avi header {header!r}")
            if not mic_path.is_file() or mic_path.stat().st_size < 44:
                failures.append("microphone.wav missing or empty")
            else:
                header = mic_path.read_bytes()[:12]
                if header[:4] != b"RIFF" or header[8:12] != b"WAVE":
                    failures.append(f"microphone.wav header {header!r}")
            if not logs_path.is_file() or "session_start" not in logs_path.read_text(encoding="utf-8"):
                failures.append("machine_logs.jsonl missing the snapshot")
            if not still_path.is_file() or still_path.read_bytes()[:2] != b"\xff\xd8":
                failures.append("main still is not a JPEG")

            speaker_path = session / "speaker_audio.wav"
            speaker_cues_path = session / "speaker_cues.jsonl"
            screen_path = session / "game_display.avi"
            screen_still_path = session / "game_display_still.jpg"
            if not speaker_path.is_file() or speaker_path.stat().st_size < 44:
                failures.append("speaker_audio.wav missing or empty")
            else:
                header = speaker_path.read_bytes()[:12]
                if header[:4] != b"RIFF" or header[8:12] != b"WAVE":
                    failures.append(f"speaker_audio.wav header {header!r}")
                with wave.open(str(speaker_path), "rb") as handle:
                    frames = handle.readframes(handle.getnframes())
                    if handle.getframerate() <= 0 or handle.getnframes() <= 0:
                        failures.append("speaker_audio.wav has no timeline")
                    if frames == b"\x00" * len(frames):
                        failures.append("speaker_audio.wav is silent after a cue")
            if not speaker_cues_path.is_file():
                failures.append("speaker_cues.jsonl missing")
            else:
                cue_lines = [json.loads(line) for line in speaker_cues_path.read_text(encoding="utf-8").splitlines() if line.strip()]
                if not cue_lines or cue_lines[0].get("cue") != "start":
                    failures.append(f"speaker_cues.jsonl cues {cue_lines!r}")
                elif "timestamp" not in cue_lines[0] or "offset" not in cue_lines[0]:
                    failures.append(f"speaker_cues.jsonl missing timestamps {cue_lines[0]!r}")
            if not screen_path.is_file() or screen_path.stat().st_size < 16:
                failures.append("game_display.avi missing or empty")
            else:
                header = screen_path.read_bytes()[:12]
                if header[:4] != b"RIFF" or header[8:12] != b"AVI ":
                    failures.append(f"game_display.avi header {header!r}")
            if not screen_still_path.is_file() or screen_still_path.read_bytes()[:2] != b"\xff\xd8":
                failures.append("game_display_still.jpg is not a JPEG")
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
                info = next((item for item in listing.get("folders") or [] if item.get("name") == folder), None)
                if not info or "duration" not in info or "rolls" not in info or "size" not in info:
                    failures.append(f"list missing recording details {info!r}")

            with http_get(base + f"/recordings/{folder_url}/preview") as response:
                preview = response.read()
                if response.status != 200 or preview[:2] != b"\xff\xd8":
                    failures.append("folder preview was not a JPEG")

            with http_get(base + f"/recordings/{folder_url}/files/main_camera.avi/preview") as response:
                preview = response.read()
                if preview[:2] != b"\xff\xd8":
                    failures.append("video preview was not a JPEG")
            with http_get(base + f"/recordings/{folder_url}/playback?file=main_camera.avi") as response:
                camera_play = read_json(response)
                if camera_play.get("has_audio") or camera_play.get("mic"):
                    failures.append(f"main_camera.avi playback attached sound {camera_play!r}")
            with http_get(base + f"/recordings/{folder_url}/playback?file=game_display.avi") as response:
                screen_play = read_json(response)
                if screen_play.get("has_audio") or screen_play.get("mic"):
                    failures.append(f"game_display.avi playback attached sound {screen_play!r}")

            with http_get(base + f"/recordings/{folder_url}/files/game_display.avi/preview") as response:
                preview = response.read()
                if preview[:2] != b"\xff\xd8":
                    failures.append("screen preview was not a JPEG")

            expect_http_error(
                base + f"/recordings/{folder_url}/files/microphone.wav/preview",
                "GET",
                None,
                404,
                failures,
                "audio preview",
            )

            with http_get(base + f"/recordings/{folder_url}/files/microphone.wav") as response:
                body = response.read()
                if body[:4] != b"RIFF":
                    failures.append("fetch microphone.wav did not return WAV bytes")

            with http_get(base + f"/recordings/{folder_url}/files/recording.json") as response:
                fetched = read_json(response)
                if fetched.get("created") != meta.get("created"):
                    failures.append("fetch recording.json mismatch")

            with http_post(
                base + "/recordings/rename_file",
                {"folder": folder, "file": "microphone.wav", "name": "room.wav"},
            ) as response:
                renamed = read_json(response)
                if renamed.get("file") != "room.wav":
                    failures.append(f"rename file payload {renamed!r}")
            if not (session / "room.wav").is_file() or (session / "microphone.wav").exists():
                failures.append("microphone.wav was not renamed to room.wav")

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

            check_extra_cameras_and_files(tmp_path, failures)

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
