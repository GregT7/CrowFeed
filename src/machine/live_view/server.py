"""Live view web page: MJPEG camera plus synchronized mic audio, served by Flask."""

from __future__ import annotations

import struct
import threading
import time
from pathlib import Path

from flask import Flask, Response, jsonify, render_template, request, send_file

from config import REPO_ROOT
from live_view.recorder import Recorder, RecordingError
from live_view.speaker_mix import cue_record

PACKAGE_DIR = Path(__file__).resolve().parent
DEFAULT_RECORDINGS_DIR = REPO_ROOT / "recordings"

AUDIO_MAGIC = b"CFAD"
MJPEG_BOUNDARY = "crowfeedframe"


class LiveHub:
    """Fan-out latest camera frames and mic chunks to HTTP clients."""

    def __init__(self, camera, mic):
        self.camera = camera
        self.mic = mic
        self.sample_rate = int(getattr(mic, "sample_rate", 16000))
        self.channels = int(getattr(mic, "channels", 1))
        self.sample_width = int(getattr(mic, "sample_width", 2))
        self._lock = threading.Lock()
        self._frame_ready = threading.Condition(self._lock)
        self._audio_ready = threading.Condition(self._lock)
        self._latest_jpeg = b""
        self._latest_video_ts = 0.0
        self._frame_id = 0
        self._latest_audio = b""
        self._latest_audio_ts = 0.0
        self._audio_id = 0
        self._audio_seq = 0
        self._stop = threading.Event()
        self._threads = []
        self._started = False
        self._frame_listeners = []
        self._audio_listeners = []

    def start(self) -> None:
        if self._started:
            return
        self._started = True
        video_thread = threading.Thread(target=self._pump_video, name="crowfeed-video", daemon=True)
        audio_thread = threading.Thread(target=self._pump_audio, name="crowfeed-audio", daemon=True)
        self._threads = [video_thread, audio_thread]
        video_thread.start()
        audio_thread.start()

    def close(self) -> None:
        self._stop.set()
        try:
            self.camera.close()
        except Exception:
            pass
        try:
            self.mic.close()
        except Exception:
            pass
        with self._lock:
            self._frame_ready.notify_all()
            self._audio_ready.notify_all()

    def snapshot(self) -> dict:
        with self._lock:
            return {
                "ok": True,
                "server_time": time.time(),
                "video_ts": self._latest_video_ts,
                "audio_ts": self._latest_audio_ts,
                "sample_rate": self.sample_rate,
                "channels": self.channels,
            }

    def wait_frame(self, last_id: int, timeout: float = 1.0):
        deadline = time.time() + timeout
        with self._frame_ready:
            while not self._stop.is_set() and self._frame_id == last_id:
                remaining = deadline - time.time()
                if remaining <= 0:
                    break
                self._frame_ready.wait(remaining)
            return self._latest_jpeg, self._latest_video_ts, self._frame_id

    def wait_audio(self, last_id: int, timeout: float = 1.0):
        deadline = time.time() + timeout
        with self._audio_ready:
            while not self._stop.is_set() and self._audio_id == last_id:
                remaining = deadline - time.time()
                if remaining <= 0:
                    break
                self._audio_ready.wait(remaining)
            return self._latest_audio, self._latest_audio_ts, self._audio_id, self._audio_seq

    def stopped(self) -> bool:
        return self._stop.is_set()

    def add_frame_listener(self, callback) -> None:
        with self._lock:
            self._frame_listeners.append(callback)

    def remove_frame_listener(self, callback) -> None:
        with self._lock:
            if callback in self._frame_listeners:
                self._frame_listeners.remove(callback)

    def add_audio_listener(self, callback) -> None:
        with self._lock:
            self._audio_listeners.append(callback)

    def remove_audio_listener(self, callback) -> None:
        with self._lock:
            if callback in self._audio_listeners:
                self._audio_listeners.remove(callback)

    def latest_jpeg(self) -> bytes:
        with self._lock:
            return self._latest_jpeg

    def _pump_video(self) -> None:
        try:
            for jpeg in self.camera.frames():
                if self._stop.is_set():
                    break
                if not jpeg:
                    continue
                timestamp = float(getattr(self.camera, "last_timestamp", 0.0) or time.time())
                with self._frame_ready:
                    self._latest_jpeg = jpeg
                    self._latest_video_ts = timestamp
                    self._frame_id += 1
                    listeners = list(self._frame_listeners)
                    self._frame_ready.notify_all()
                for callback in listeners:
                    try:
                        callback(jpeg, timestamp)
                    except Exception:
                        pass
        except Exception:
            if not self._stop.is_set():
                self._stop.set()

    def _pump_audio(self) -> None:
        try:
            for chunk in self.mic.chunks():
                if self._stop.is_set():
                    break
                if not chunk:
                    continue
                timestamp = float(getattr(self.mic, "last_timestamp", 0.0) or time.time())
                with self._audio_ready:
                    self._latest_audio = chunk
                    self._latest_audio_ts = timestamp
                    self._audio_id += 1
                    self._audio_seq += 1
                    listeners = list(self._audio_listeners)
                    self._audio_ready.notify_all()
                for callback in listeners:
                    try:
                        callback(chunk, timestamp)
                    except Exception:
                        pass
        except Exception:
            if not self._stop.is_set():
                self._stop.set()


def pack_audio_frame(seq: int, timestamp: float, payload: bytes) -> bytes:
    header = struct.pack("<4sIdI", AUDIO_MAGIC, int(seq) & 0xFFFFFFFF, float(timestamp), len(payload))
    return header + payload


def create_app(camera, mic, recordings_dir=None, log_path=None, display=None, audio=None) -> Flask:
    """Serve this camera and mic. shutdown_app() closes both."""
    hub = LiveHub(camera, mic)
    hub.start()
    recorder = Recorder(
        Path(recordings_dir) if recordings_dir is not None else DEFAULT_RECORDINGS_DIR,
        log_path=Path(log_path) if log_path is not None else None,
        sample_rate=hub.sample_rate,
        channels=hub.channels,
        sample_width=hub.sample_width,
        fps=float(getattr(camera, "fps", 8.0) or 8.0),
        width=int(getattr(camera, "width", 640) or 640),
        height=int(getattr(camera, "height", 480) or 480),
    )
    recorder.capture_screen = callable(getattr(display, "snapshot_jpeg", None))
    recorder.capture_speaker = callable(getattr(audio, "add_play_listener", None))
    if recorder.capture_screen:
        recorder.screen_width = int(getattr(display, "width", 1024) or 1024)
        recorder.screen_height = int(getattr(display, "height", 600) or 600)
    hub.add_frame_listener(recorder.add_frame)
    hub.add_audio_listener(recorder.add_audio)

    capture_stop = threading.Event()
    screen_thread = None

    def on_speaker_play(cue, path, timestamp) -> None:
        if not recorder.recording():
            return
        try:
            recorder.add_speaker_cue(cue_record(cue, path, timestamp))
        except Exception:
            pass

    if recorder.capture_speaker:
        audio.add_play_listener(on_speaker_play)

    def grab_screen() -> None:
        if not recorder.capture_screen or not recorder.recording():
            return
        try:
            jpeg = display.snapshot_jpeg()
        except Exception:
            jpeg = b""
        if jpeg:
            recorder.add_screen_frame(jpeg, time.time())

    def pump_screen() -> None:
        interval = 1.0 / max(float(recorder.fps), 1.0)
        while not capture_stop.is_set() and not hub.stopped():
            started = time.time()
            grab_screen()
            remaining = interval - (time.time() - started)
            if remaining > 0:
                capture_stop.wait(remaining)

    if recorder.capture_screen:
        screen_thread = threading.Thread(target=pump_screen, name="crowfeed-screen", daemon=True)
        screen_thread.start()

    app = Flask(
        __name__,
        template_folder=str(PACKAGE_DIR / "templates"),
        static_folder=str(PACKAGE_DIR / "static"),
    )
    app.config["CROWFEED_HUB"] = hub
    app.config["CROWFEED_RECORDER"] = recorder
    app.config["CROWFEED_AUDIO"] = audio
    app.config["CROWFEED_SPEAKER_TAP"] = on_speaker_play
    app.config["CROWFEED_CAPTURE_STOP"] = capture_stop
    app.config["CROWFEED_SCREEN_THREAD"] = screen_thread
    app.config["CROWFEED_GRAB_SCREEN"] = grab_screen

    @app.route("/")
    def index():
        return render_template("live.html")

    @app.route("/health")
    def health():
        return jsonify({"ok": True, "status": "ok"})

    @app.route("/sync")
    def sync():
        return jsonify(hub.snapshot())

    @app.route("/video")
    def video():
        def generate():
            last_id = 0
            while not hub.stopped():
                jpeg, timestamp, frame_id = hub.wait_frame(last_id, timeout=1.0)
                if not jpeg or frame_id == last_id:
                    continue
                last_id = frame_id
                header = (
                    f"--{MJPEG_BOUNDARY}\r\n"
                    "Content-Type: image/jpeg\r\n"
                    f"Content-Length: {len(jpeg)}\r\n"
                    f"X-Timestamp: {timestamp:.6f}\r\n"
                    "\r\n"
                ).encode("ascii")
                yield header + jpeg + b"\r\n"

        return Response(
            generate(),
            mimetype=f"multipart/x-mixed-replace; boundary={MJPEG_BOUNDARY}",
            headers={"Cache-Control": "no-cache, no-store, must-revalidate", "Pragma": "no-cache"},
        )

    @app.route("/audio")
    def audio():
        def generate():
            last_id = 0
            while not hub.stopped():
                chunk, timestamp, audio_id, seq = hub.wait_audio(last_id, timeout=1.0)
                if not chunk or audio_id == last_id:
                    continue
                last_id = audio_id
                yield pack_audio_frame(seq, timestamp, chunk)

        return Response(
            generate(),
            mimetype="application/octet-stream",
            headers={
                "Cache-Control": "no-cache, no-store, must-revalidate",
                "X-Audio-Magic": "CFAD",
                "X-Sample-Rate": str(hub.sample_rate),
                "X-Channels": str(hub.channels),
                "X-Sample-Width": str(hub.sample_width),
                "X-Encoding": "pcm_s16le",
            },
        )

    def _recording_error(exc: RecordingError):
        return jsonify({"ok": False, "error": str(exc)}), exc.status

    def _json_body() -> dict:
        payload = request.get_json(silent=True)
        return payload if isinstance(payload, dict) else {}

    @app.route("/recordings/start", methods=["POST"])
    def recordings_start():
        try:
            result = recorder.start()
            latest = hub.latest_jpeg()
            if latest:
                recorder.add_frame(latest, time.time())
            grab_screen()
            return jsonify(result)
        except RecordingError as exc:
            return _recording_error(exc)

    @app.route("/recordings/stop", methods=["POST"])
    def recordings_stop():
        try:
            return jsonify(recorder.stop())
        except RecordingError as exc:
            return _recording_error(exc)

    @app.route("/recordings")
    def recordings_list():
        return jsonify(recorder.list_recordings())

    @app.route("/recordings/rename", methods=["POST"])
    def recordings_rename_folder():
        body = _json_body()
        try:
            return jsonify(recorder.rename_folder(body.get("folder", ""), body.get("name", "")))
        except RecordingError as exc:
            return _recording_error(exc)

    @app.route("/recordings/rename_file", methods=["POST"])
    def recordings_rename_file():
        body = _json_body()
        try:
            return jsonify(
                recorder.rename_file(body.get("folder", ""), body.get("file", ""), body.get("name", ""))
            )
        except RecordingError as exc:
            return _recording_error(exc)

    @app.route("/recordings/<folder>/preview")
    def recordings_folder_preview(folder):
        try:
            path = recorder.preview_path(folder)
        except RecordingError as exc:
            return _recording_error(exc)
        return send_file(path, mimetype="image/jpeg", max_age=0)

    @app.route("/recordings/<folder>/files/<filename>/preview")
    def recordings_file_preview(folder, filename):
        try:
            path = recorder.preview_path(folder, filename)
        except RecordingError as exc:
            return _recording_error(exc)
        return send_file(path, mimetype="image/jpeg", max_age=0)

    @app.route("/recordings/<folder>/files/<filename>")
    def recordings_file(folder, filename):
        try:
            path = recorder.file_path(folder, filename)
        except RecordingError as exc:
            return _recording_error(exc)
        return send_file(path, max_age=0, as_attachment=False, download_name=path.name)

    @app.teardown_appcontext
    def _teardown(_exc):
        return None

    return app


def shutdown_app(app: Flask) -> None:
    recorder = app.config.get("CROWFEED_RECORDER")
    hub = app.config.get("CROWFEED_HUB")
    capture_stop = app.config.get("CROWFEED_CAPTURE_STOP")
    screen_thread = app.config.get("CROWFEED_SCREEN_THREAD")
    audio = app.config.get("CROWFEED_AUDIO")
    speaker_tap = app.config.get("CROWFEED_SPEAKER_TAP")
    if capture_stop is not None:
        capture_stop.set()
    if screen_thread is not None:
        screen_thread.join(timeout=2.0)
    if audio is not None and speaker_tap is not None:
        remover = getattr(audio, "remove_play_listener", None)
        if callable(remover):
            remover(speaker_tap)
    if recorder is not None:
        if hub is not None:
            hub.remove_frame_listener(recorder.add_frame)
            hub.remove_audio_listener(recorder.add_audio)
        recorder.close()
    if hub is not None:
        hub.close()
