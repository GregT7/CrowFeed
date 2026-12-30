"""USB camera placeholder. Later multi-camera hardware uses a USB hub."""

from __future__ import annotations

import io
import math
import time
from typing import Iterator, Optional


class UsbCamera:
    """Second camera source until a USB camera is attached.

    MVP hardware has one CSI camera. This source keeps the software path
    for a USB view so the app can list and select more than one camera.
    """

    def __init__(
        self,
        width: int = 320,
        height: int = 240,
        fps: float = 20.0,
        config: Optional[dict] = None,
    ):
        cfg = config or {}
        self.id = "usb"
        self.name = "USB camera"
        self.width = int(cfg.get("camera_width", width))
        self.height = int(cfg.get("camera_height", height))
        self.fps = float(cfg.get("camera_fps", fps))
        self.last_timestamp = 0.0
        self._closed = False
        self._frame_index = 0

    def frames(self) -> Iterator[bytes]:
        interval = 1.0 / max(self.fps, 1.0)
        while not self._closed:
            started = time.time()
            jpeg = self._encode_frame(started)
            self.last_timestamp = started
            yield jpeg
            elapsed = time.time() - started
            remaining = interval - elapsed
            if remaining > 0 and not self._closed:
                time.sleep(remaining)

    def close(self) -> None:
        self._closed = True

    def _encode_frame(self, timestamp: float) -> bytes:
        try:
            from PIL import Image, ImageDraw, ImageFont
        except ImportError as exc:
            raise RuntimeError("USB camera placeholder needs pillow") from exc

        self._frame_index += 1
        image = Image.new("RGB", (self.width, self.height), (22, 18, 32))
        draw = ImageDraw.Draw(image)
        t = timestamp
        cx = int((self.width * 0.5) + math.cos(t * 1.5) * (self.width * 0.26))
        cy = int((self.height * 0.5) + math.sin(t * 1.1) * (self.height * 0.2))
        radius = 16 + int(5 * (1 + math.cos(t * 2.6)))
        draw.rectangle(
            (cx - radius, cy - radius, cx + radius, cy + radius),
            fill=(70, 140, 210),
            outline=(160, 200, 255),
        )
        stamp = time.strftime("%H:%M:%S", time.localtime(timestamp))
        label = f"USB {stamp} #{self._frame_index}"
        try:
            font = ImageFont.load_default()
        except Exception:
            font = None
        draw.text((8, self.height - 18), label, fill=(230, 230, 230), font=font)
        buffer = io.BytesIO()
        image.save(buffer, format="JPEG", quality=70)
        return buffer.getvalue()
