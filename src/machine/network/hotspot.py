"""Set and report the CrowFeed Wi-Fi hotspot without printing secrets."""

from __future__ import annotations

import json
import os
import re
import stat
import subprocess
from pathlib import Path

from config import REPO_ROOT
from hardware import is_raspberry_pi

SSID_RE = re.compile(r"^[A-Za-z0-9._-]{1,32}$")
CONNECTION_NAME = "CrowFeedHotspot"
DEFAULT_SSID = "CrowFeed"


def using_mock(mock: bool | None = None) -> bool:
    if mock is not None:
        return bool(mock)
    return not is_raspberry_pi()


def store_path() -> Path:
    override = os.environ.get("CROWFEED_HOTSPOT_STORE", "").strip()
    if override:
        return Path(override)
    return REPO_ROOT / "logs" / "hotspot.json"


def keyfile_path() -> Path:
    override = os.environ.get("CROWFEED_HOTSPOT_KEYFILE", "").strip()
    if override:
        return Path(override)
    return REPO_ROOT / "logs" / "CrowFeedHotspot.nmconnection"


def validate_ssid(ssid) -> str:
    text = str(ssid or "").strip()
    if not SSID_RE.match(text):
        raise ValueError(
            "SSID must be 1-32 letters, digits, dot, dash, or underscore"
        )
    return text


def validate_password(password) -> str:
    text = password if isinstance(password, str) else ""
    if "\n" in text or "\r" in text:
        raise ValueError("Wi-Fi password cannot contain line breaks")
    if not (8 <= len(text) <= 63):
        raise ValueError("Wi-Fi password must be 8 to 63 characters")
    if any(ord(ch) < 32 or ord(ch) > 126 for ch in text):
        raise ValueError("Wi-Fi password must be printable ASCII")
    return text


def redact(text: str, secrets) -> str:
    cleaned = str(text or "")
    for secret in secrets:
        if secret:
            cleaned = cleaned.replace(str(secret), "***")
    return cleaned


def safe_error(exc: BaseException, secrets=()) -> str:
    return redact(str(exc) or exc.__class__.__name__, secrets)


def _write_private(path: Path, payload) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    if isinstance(payload, str):
        tmp.write_text(payload, encoding="utf-8")
    else:
        tmp.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    try:
        os.chmod(tmp, stat.S_IRUSR | stat.S_IWUSR)
    except OSError:
        pass
    tmp.replace(path)
    try:
        os.chmod(path, stat.S_IRUSR | stat.S_IWUSR)
    except OSError:
        pass


def _read_store() -> dict:
    path = store_path()
    if not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}
    return data if isinstance(data, dict) else {}


def _nmcli(args, secrets=()) -> str:
    completed = subprocess.run(
        ["nmcli", *args],
        capture_output=True,
        text=True,
        timeout=30,
    )
    if completed.returncode != 0:
        detail = (completed.stderr or completed.stdout or "nmcli failed").strip()
        raise RuntimeError(redact(detail, secrets) or "nmcli failed")
    return completed.stdout or ""


def _hotspot_active() -> bool:
    try:
        output = _nmcli(["-t", "-f", "NAME,TYPE,DEVICE", "connection", "show", "--active"])
    except (OSError, RuntimeError, subprocess.TimeoutExpired):
        return False
    for line in output.splitlines():
        name = line.split(":", 1)[0].strip()
        if name == CONNECTION_NAME:
            return True
    return False


def public_status(mock: bool | None = None) -> dict:
    mock_mode = using_mock(mock)
    stored = _read_store()
    ssid = str(stored.get("ssid") or "")
    password_set = bool(stored.get("password_set") or stored.get("password"))
    applied = bool(stored.get("applied"))
    status = {
        "ok": True,
        "mode": "mock" if mock_mode else "pi",
        "ssid": ssid,
        "password_set": password_set,
        "applied": applied,
        "active": False,
        "radio_changed": False,
    }
    if mock_mode:
        return status
    status["active"] = _hotspot_active()
    status["radio_changed"] = bool(stored.get("radio_changed"))
    return status


def _write_nm_keyfile(ssid: str, password: str) -> Path:
    path = keyfile_path()
    body = (
        "[connection]\n"
        f"id={CONNECTION_NAME}\n"
        "type=wifi\n"
        "interface-name=wlan0\n"
        "autoconnect=true\n"
        "\n"
        "[wifi]\n"
        "mode=ap\n"
        f"ssid={ssid}\n"
        "band=bg\n"
        "\n"
        "[wifi-security]\n"
        "key-mgmt=wpa-psk\n"
        f"psk={password}\n"
        "\n"
        "[ipv4]\n"
        "method=shared\n"
        "\n"
        "[ipv6]\n"
        "method=disabled\n"
    )
    _write_private(path, body)
    return path


def _apply_pi(ssid: str, password: str) -> None:
    keyfile = _write_nm_keyfile(ssid, password)
    secrets = (password,)
    try:
        _nmcli(["connection", "delete", CONNECTION_NAME], secrets=secrets)
    except RuntimeError:
        pass
    try:
        _nmcli(["connection", "load", str(keyfile)], secrets=secrets)
    except RuntimeError:
        system_dir = Path("/etc/NetworkManager/system-connections")
        target = system_dir / f"{CONNECTION_NAME}.nmconnection"
        try:
            target.write_text(keyfile.read_text(encoding="utf-8"), encoding="utf-8")
            os.chmod(target, stat.S_IRUSR | stat.S_IWUSR)
            _nmcli(["connection", "reload"], secrets=secrets)
        except OSError as exc:
            raise RuntimeError(
                "Could not install the hotspot connection. "
                "Run the setup CLI with sudo on the Pi."
            ) from exc
    _nmcli(["connection", "up", CONNECTION_NAME], secrets=secrets)


def apply_hotspot(ssid, password, mock: bool | None = None) -> dict:
    ssid = validate_ssid(ssid)
    password = validate_password(password)
    mock_mode = using_mock(mock)
    if mock_mode:
        _write_private(
            store_path(),
            {
                "ssid": ssid,
                "password": password,
                "password_set": True,
                "applied": True,
                "mode": "mock",
                "radio_changed": False,
            },
        )
        return public_status(mock=True)
    _apply_pi(ssid, password)
    _write_private(
        store_path(),
        {
            "ssid": ssid,
            "password_set": True,
            "applied": True,
            "mode": "pi",
            "radio_changed": True,
        },
    )
    return public_status(mock=False)
