"""Pi Camera Module 3 Wide via picamera2 / libcamera. Import picamera2 only on Pi."""

from __future__ import annotations

import io
import time
from typing import Iterator, Optional


class PiCamera:
    """CSI camera JPEG source. picamera2 is imported only when this class starts."""

    def __init__(
        self,
        width: int = 640,
        height: int = 480,
        fps: float = 20.0,
        config: Optional[dict] = None,
    ):
        cfg = config or {}
        self.id = "csi"
        self.name = "CSI camera"
        self.width = int(cfg.get("camera_width", width))
        self.height = int(cfg.get("camera_height", height))
        self.fps = float(cfg.get("camera_fps", fps))
        self.last_timestamp = 0.0
        self._closed = False
        self._picam = None
        self._start()

    def _start(self) -> None:
        from picamera2 import Picamera2

        picam = Picamera2()
        video_config = picam.create_video_configuration(
            main={"size": (self.width, self.height), "format": "RGB888"}
        )
        picam.configure(video_config)
        picam.start()
        time.sleep(0.2)
        self._picam = picam

    def frames(self) -> Iterator[bytes]:
        interval = 1.0 / max(self.fps, 1.0)
        while not self._closed and self._picam is not None:
            started = time.time()
            jpeg = self._capture_jpeg()
            self.last_timestamp = started
            if jpeg:
                yield jpeg
            elapsed = time.time() - started
            remaining = interval - elapsed
            if remaining > 0 and not self._closed:
                time.sleep(remaining)

    def close(self) -> None:
        self._closed = True
        picam = self._picam
        self._picam = None
        if picam is None:
            return
        try:
            picam.stop()
        except Exception:
            pass
        try:
            picam.close()
        except Exception:
            pass

    def _capture_jpeg(self) -> bytes:
        picam = self._picam
        if picam is None:
            return b""
        buffer = io.BytesIO()
        try:
            picam.capture_file(buffer, format="jpeg")
            data = buffer.getvalue()
            if data.startswith(b"\xff\xd8"):
                return data
        except Exception:
            buffer = io.BytesIO()
        return self._encode_array_jpeg(picam)

    def _encode_array_jpeg(self, picam) -> bytes:
        array = picam.capture_array()
        try:
            from PIL import Image
        except ImportError as exc:
            raise RuntimeError("Pi camera JPEG fallback needs pillow") from exc
        image = Image.fromarray(array)
        if image.mode != "RGB":
            image = image.convert("RGB")
        buffer = io.BytesIO()
        image.save(buffer, format="JPEG", quality=70)
        return buffer.getvalue()
