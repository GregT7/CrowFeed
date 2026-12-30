"""Pi temperature and free memory, with Windows mock values so tests run."""

from __future__ import annotations

import socket
import threading
from datetime import datetime, timezone
from pathlib import Path
from typing import Optional

# Stable bench numbers. Tests and --mock runs use these on Windows.
WINDOWS_TEMPERATURE_C = 42.0
WINDOWS_FREE_MEMORY_BYTES = 256 * 1024 * 1024

THERMAL_PATH = Path("/sys/class/thermal/thermal_zone0/temp")
MEMINFO_PATH = Path("/proc/meminfo")
MODEL_PATH = Path("/proc/device-tree/model")


def is_raspberry_pi() -> bool:
    try:
        model = MODEL_PATH.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return False
    return "raspberry pi" in model.lower()


def read_stats(*, mock: Optional[bool] = None) -> dict:
    """Return temperature_c and free_memory_bytes. Mock when not on a Pi."""
    use_mock = (not is_raspberry_pi()) if mock is None else bool(mock)
    if use_mock:
        temperature_c = WINDOWS_TEMPERATURE_C
        free_memory_bytes = WINDOWS_FREE_MEMORY_BYTES
    else:
        temperature_c = _pi_temperature_c()
        free_memory_bytes = _pi_free_memory_bytes()
        if temperature_c is None:
            temperature_c = WINDOWS_TEMPERATURE_C
        if free_memory_bytes is None:
            free_memory_bytes = WINDOWS_FREE_MEMORY_BYTES
    return {
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "temperature_c": float(temperature_c),
        "free_memory_bytes": int(free_memory_bytes),
        "hostname": socket.gethostname(),
        "model": _model(use_mock),
    }


def _model(use_mock: bool) -> str:
    try:
        model = MODEL_PATH.read_text(encoding="utf-8", errors="ignore").replace("\x00", "").strip()
    except OSError:
        model = ""
    if model:
        return model
    return "Windows bench" if use_mock else "Raspberry Pi"


def _pi_temperature_c() -> Optional[float]:
    try:
        raw = THERMAL_PATH.read_text(encoding="utf-8").strip()
        return int(raw) / 1000.0
    except (OSError, ValueError):
        return None


def _pi_free_memory_bytes() -> Optional[int]:
    try:
        for line in MEMINFO_PATH.read_text(encoding="utf-8").splitlines():
            if line.startswith("MemAvailable:"):
                parts = line.split()
                return int(parts[1]) * 1024
    except (OSError, ValueError, IndexError):
        return None
    return None


class StatsSampler:
    """Write temperature and free memory into the store on an interval."""

    def __init__(self, store, interval_s: float = 5.0, mock: Optional[bool] = None):
        self.store = store
        self.interval_s = max(0.2, float(interval_s))
        self.mock = mock
        self._stop = threading.Event()
        self._thread: Optional[threading.Thread] = None

    def start(self) -> None:
        if self._thread is not None:
            return
        self.sample_once()
        self._thread = threading.Thread(target=self._run, name="crowfeed-stats", daemon=True)
        self._thread.start()

    def sample_once(self) -> dict:
        sample = read_stats(mock=self.mock)
        self.store.insert_stats(
            timestamp=sample["timestamp"],
            temperature_c=sample["temperature_c"],
            free_memory_bytes=sample["free_memory_bytes"],
        )
        return sample

    def close(self) -> None:
        self._stop.set()
        thread = self._thread
        self._thread = None
        if thread is not None:
            thread.join(timeout=2.0)

    def _run(self) -> None:
        while not self._stop.wait(self.interval_s):
            try:
                self.sample_once()
            except Exception:
                continue
