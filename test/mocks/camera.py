"""Generated JPEG camera for Windows tests without a webcam."""

from __future__ import annotations

import io
import math
import time
from typing import Iterator, Optional

from PIL import Image, ImageDraw, ImageFont


class MockCamera:
    """Yield changing JPEG frames with a moving shape and timestamp."""

    def __init__(
        self,
        width: int = 320,
        height: int = 240,
        fps: float = 20.0,
        config: Optional[dict] = None,
        camera_id: str = "csi",
        name: str = "CSI camera",
        fill: tuple[int, int, int] = (220, 180, 40),
        background: tuple[int, int, int] = (18, 28, 22),
        shape: str = "ellipse",
    ):
        cfg = config or {}
        self.id = str(camera_id)
        self.name = str(name)
        self.width = int(cfg.get("camera_width", width))
        self.height = int(cfg.get("camera_height", height))
        self.fps = float(cfg.get("camera_fps", fps))
        self.fill = fill
        self.background = background
        self.shape = shape
        self.last_timestamp = 0.0
        self._closed = False
        self._frame_index = 0
        try:
            self._font = ImageFont.load_default()
        except Exception:
            self._font = None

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
        self._frame_index += 1
        image = Image.new("RGB", (self.width, self.height), self.background)
        draw = ImageDraw.Draw(image)

        t = timestamp
        cx = int((self.width * 0.5) + math.sin(t * 1.7) * (self.width * 0.28))
        cy = int((self.height * 0.5) + math.cos(t * 1.3) * (self.height * 0.22))
        radius = 18 + int(6 * (1 + math.sin(t * 3.0)))
        box = (cx - radius, cy - radius, cx + radius, cy + radius)
        if self.shape == "rectangle":
            draw.rectangle(box, fill=self.fill, outline=(255, 230, 120))
        else:
            draw.ellipse(box, fill=self.fill, outline=(255, 230, 120))

        bar_x = int((t * 40) % max(self.width - 20, 1))
        draw.rectangle((bar_x, 8, bar_x + 20, 18), fill=(80, 180, 120))

        stamp = time.strftime("%H:%M:%S", time.localtime(timestamp))
        millis = int((timestamp % 1) * 1000)
        label = f"{self.name} {stamp}.{millis:03d} #{self._frame_index}"
        draw.text((8, self.height - 18), label, fill=(230, 230, 230), font=self._font)

        buffer = io.BytesIO()
        image.save(buffer, format="JPEG", quality=70)
        return buffer.getvalue()
