"""Live view web page: MJPEG camera plus synchronized mic audio, served by Flask."""

from __future__ import annotations

import struct
import threading
import time
from pathlib import Path
from typing import Optional

from flask import Flask, Response, jsonify, render_template, request

PACKAGE_DIR = Path(__file__).resolve().parent

AUDIO_MAGIC = b"CFAD"
MJPEG_BOUNDARY = "crowfeedframe"


def camera_id_of(camera, index: int = 0) -> str:
    raw = getattr(camera, "id", None) or getattr(camera, "camera_id", None)
    if raw:
        return str(raw)
    return "csi" if index == 0 else f"camera{index}"


def camera_name_of(camera, camera_id: str) -> str:
    raw = getattr(camera, "name", None)
    return str(raw) if raw else camera_id


def normalize_cameras(camera=None, cameras=None) -> list:
    """Accept the old single camera or a list of camera sources."""
    if cameras is None:
        if camera is None:
            raise ValueError("create_app needs a camera or cameras")
        sources = [camera]
    else:
        sources = list(cameras)
        if not sources and camera is not None:
            sources = [camera]
    if not sources:
        raise ValueError("create_app needs at least one camera")
    seen = set()
    for index, source in enumerate(sources):
        camera_id = camera_id_of(source, index)
        if camera_id in seen:
            camera_id = f"{camera_id}-{index}"
        seen.add(camera_id)
        source.id = camera_id
        source.name = camera_name_of(source, camera_id)
    return sources


class LiveHub:
    """Fan-out latest camera frames and mic chunks to HTTP clients."""

    def __init__(self, camera, mic, cameras=None):
        sources = normalize_cameras(camera=camera, cameras=cameras)
        self.cameras = {source.id: source for source in sources}
        self.camera_order = [source.id for source in sources]
        self.default_camera_id = self.camera_order[0]
        self.camera = self.cameras[self.default_camera_id]
        self.mic = mic
        self.sample_rate = int(getattr(mic, "sample_rate", 16000))
        self.channels = int(getattr(mic, "channels", 1))
        self.sample_width = int(getattr(mic, "sample_width", 2))
        self._lock = threading.Lock()
        self._frame_ready = threading.Condition(self._lock)
        self._audio_ready = threading.Condition(self._lock)
        self._frames = {
            camera_id: {"jpeg": b"", "ts": 0.0, "frame_id": 0} for camera_id in self.camera_order
        }
        self._latest_audio = b""
        self._latest_audio_ts = 0.0
        self._audio_id = 0
        self._audio_seq = 0
        self._stop = threading.Event()
        self._threads = []
        self._started = False

    def list_cameras(self) -> list[dict]:
        return [
            {"id": camera_id, "name": camera_name_of(self.cameras[camera_id], camera_id)}
            for camera_id in self.camera_order
        ]

    def has_camera(self, camera_id: str) -> bool:
        return camera_id in self.cameras

    def start(self) -> None:
        if self._started:
            return
        self._started = True
        threads = []
        for camera_id in self.camera_order:
            video_thread = threading.Thread(
                target=self._pump_video,
                args=(camera_id,),
                name=f"crowfeed-video-{camera_id}",
                daemon=True,
            )
            threads.append(video_thread)
        audio_thread = threading.Thread(target=self._pump_audio, name="crowfeed-audio", daemon=True)
        threads.append(audio_thread)
        self._threads = threads
        for thread in threads:
            thread.start()

    def close(self) -> None:
        self._stop.set()
        for camera in self.cameras.values():
            try:
                camera.close()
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
            latest = self._frames[self.default_camera_id]
            return {
                "ok": True,
                "server_time": time.time(),
                "video_ts": latest["ts"],
                "audio_ts": self._latest_audio_ts,
                "sample_rate": self.sample_rate,
                "channels": self.channels,
            }

    def wait_frame(self, last_id: int, timeout: float = 1.0, camera_id: Optional[str] = None):
        camera_id = camera_id or self.default_camera_id
        deadline = time.time() + timeout
        with self._frame_ready:
            while not self._stop.is_set() and self._frames[camera_id]["frame_id"] == last_id:
                remaining = deadline - time.time()
                if remaining <= 0:
                    break
                self._frame_ready.wait(remaining)
            latest = self._frames[camera_id]
            return latest["jpeg"], latest["ts"], latest["frame_id"]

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

    def _pump_video(self, camera_id: str) -> None:
        camera = self.cameras[camera_id]
        try:
            for jpeg in camera.frames():
                if self._stop.is_set():
                    break
                if not jpeg:
                    continue
                timestamp = float(getattr(camera, "last_timestamp", 0.0) or time.time())
                with self._frame_ready:
                    latest = self._frames[camera_id]
                    latest["jpeg"] = jpeg
                    latest["ts"] = timestamp
                    latest["frame_id"] += 1
                    self._frame_ready.notify_all()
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
                    self._audio_ready.notify_all()
        except Exception:
            if not self._stop.is_set():
                self._stop.set()


def pack_audio_frame(seq: int, timestamp: float, payload: bytes) -> bytes:
    header = struct.pack("<4sIdI", AUDIO_MAGIC, int(seq) & 0xFFFFFFFF, float(timestamp), len(payload))
    return header + payload


def create_app(camera=None, mic=None, cameras=None) -> Flask:
    """Serve these cameras and mic. shutdown_app() closes them."""
    hub = LiveHub(camera, mic, cameras=cameras)
    hub.start()

    app = Flask(
        __name__,
        template_folder=str(PACKAGE_DIR / "templates"),
        static_folder=str(PACKAGE_DIR / "static"),
    )
    app.config["CROWFEED_HUB"] = hub

    @app.route("/")
    def index():
        return render_template("live.html")

    @app.route("/health")
    def health():
        return jsonify({"ok": True, "status": "ok"})

    @app.route("/sync")
    def sync():
        return jsonify(hub.snapshot())

    @app.route("/cameras")
    def cameras():
        return jsonify(
            {
                "ok": True,
                "cameras": hub.list_cameras(),
                "main": hub.default_camera_id,
            }
        )

    @app.route("/video")
    def video():
        camera_id = (request.args.get("camera") or hub.default_camera_id).strip()
        if not hub.has_camera(camera_id):
            return jsonify({"ok": False, "error": "unknown camera", "camera": camera_id}), 404

        def generate():
            last_id = 0
            while not hub.stopped():
                jpeg, timestamp, frame_id = hub.wait_frame(
                    last_id, timeout=1.0, camera_id=camera_id
                )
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

    @app.teardown_appcontext
    def _teardown(_exc):
        return None

    return app


def shutdown_app(app: Flask) -> None:
    hub = app.config.get("CROWFEED_HUB")
    if hub is not None:
        hub.close()
