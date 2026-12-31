"""The Wi-Fi name and IP address this machine is really using."""

from __future__ import annotations

import re
import socket
import subprocess
import sys
import threading
import time
from typing import Callable, Optional

CACHE_S = 15.0

_lock = threading.Lock()
_cached: Optional[dict] = None
_cached_at = 0.0


def _run(command: list[str]) -> str:
    try:
        done = subprocess.run(
            command,
            capture_output=True,
            text=True,
            errors="replace",
            timeout=4,
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )
    except (OSError, subprocess.SubprocessError):
        return ""
    return (done.stdout or "") if done.returncode == 0 else ""


def _split(line: str) -> list[str]:
    """Fields of one terse nmcli line, where a literal colon is escaped."""
    fields, current, escaped = [], "", False
    for ch in line:
        if escaped:
            current += ch
            escaped = False
        elif ch == "\\":
            escaped = True
        elif ch == ":":
            fields.append(current)
            current = ""
        else:
            current += ch
    fields.append(current)
    return fields


def _nmcli_address(device: str, run: Callable) -> str:
    out = run(["nmcli", "-g", "IP4.ADDRESS", "device", "show", device]).strip()
    return out.split("|")[0].strip().split("/")[0] if out else ""


def read_nmcli(run: Callable = _run) -> dict:
    """Wi-Fi SSID and IPv4 address from NetworkManager, hotspot included."""
    wifi = ip = wired = ""
    out = run(["nmcli", "-t", "-f", "UUID,TYPE,DEVICE,NAME", "connection", "show", "--active"])
    for line in out.splitlines():
        fields = _split(line)
        if len(fields) < 4:
            continue
        uuid, kind, device, name = fields[:4]
        if kind == "802-11-wireless" and not wifi:
            ssid = run(["nmcli", "-g", "802-11-wireless.ssid", "connection", "show", "uuid", uuid]).strip()
            wifi = ":".join(_split(ssid)) if ssid else name
            ip = _nmcli_address(device, run)
        elif kind == "802-3-ethernet" and not wired:
            wired = device
    if not ip and wired:
        ip = _nmcli_address(wired, run)
    return {"wifi": wifi, "ip": ip}


def read_netsh(run: Callable = _run) -> str:
    out = run(["netsh", "wlan", "show", "interfaces"])
    match = re.search(r"^\s*SSID\s*:\s*(.+?)\s*$", out, re.MULTILINE)
    return match.group(1) if match else ""


def _route_address() -> str:
    """The address of the interface that carries outgoing traffic."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        # Connecting a UDP socket sends nothing.
        sock.connect(("192.0.2.1", 9))
        address = sock.getsockname()[0]
    except OSError:
        return ""
    finally:
        sock.close()
    return "" if address.startswith(("127.", "0.")) else address


def read_network() -> dict:
    """{"wifi": ssid, "ip": address}, each empty when unknown."""
    if sys.platform.startswith("win"):
        status = {"wifi": read_netsh(), "ip": ""}
    else:
        status = read_nmcli()
    if not status["ip"]:
        status["ip"] = _route_address()
    return status


def network_status(max_age: float = CACHE_S) -> dict:
    global _cached, _cached_at
    with _lock:
        if _cached is None or time.monotonic() - _cached_at >= max_age:
            _cached = read_network()
            _cached_at = time.monotonic()
        return dict(_cached)
