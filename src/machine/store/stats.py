"""Pi temperature, free memory, and network. Other machines report none."""

from __future__ import annotations

import socket
import threading
from datetime import datetime, timezone
from pathlib import Path
from typing import Optional

THERMAL_PATH = Path("/sys/class/thermal/thermal_zone0/temp")
MEMINFO_PATH = Path("/proc/meminfo")
MODEL_PATH = Path("/proc/device-tree/model")


def is_raspberry_pi() -> bool:
    try:
        model = MODEL_PATH.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return False
    return "raspberry pi" in model.lower()


def read_stats(*, network: bool = False) -> dict:
    """Real readings from a Pi. Readings that are unavailable stay None."""
    pi = is_raspberry_pi()
    sample = {
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "is_pi": pi,
        "temperature_c": _pi_temperature_c() if pi else None,
        "free_memory_bytes": _pi_free_memory_bytes() if pi else None,
        "hostname": socket.gethostname(),
        "model": _model() if pi else None,
        "wifi": None,
        "ip": None,
    }
    if pi and network:
        from network.status import network_status

        status = network_status()
        sample["wifi"] = status.get("wifi") or None
        sample["ip"] = status.get("ip") or None
    return sample


def _model() -> Optional[str]:
    try:
        model = MODEL_PATH.read_text(encoding="utf-8", errors="ignore").replace("\x00", "").strip()
    except OSError:
        model = ""
    return model or None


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
    """Write Pi readings into the store on an interval."""

    def __init__(self, store, interval_s: float = 5.0):
        self.store = store
        self.interval_s = max(0.2, float(interval_s))
        self._stop = threading.Event()
        self._thread: Optional[threading.Thread] = None

    def start(self) -> None:
        if self._thread is not None or not is_raspberry_pi():
            return
        self.sample_once()
        self._thread = threading.Thread(target=self._run, name="crowfeed-stats", daemon=True)
        self._thread.start()

    def sample_once(self) -> dict:
        sample = read_stats(network=True)
        self.store.insert_stats(
            timestamp=sample["timestamp"],
            temperature_c=sample["temperature_c"],
            free_memory_bytes=sample["free_memory_bytes"],
            wifi=sample["wifi"],
            ip=sample["ip"],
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
