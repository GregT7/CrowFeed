"""Operator-only SSH: keys in, passwords out. Never stores a private key."""

from __future__ import annotations

import json
import os
import re
import stat
import subprocess
from pathlib import Path

from config import REPO_ROOT
from network.hotspot import redact, using_mock

PUBLIC_KEY_RE = re.compile(
    r"^(ssh-(?:ed25519|rsa)|ecdsa-sha2-nistp(?:256|384|521)) [A-Za-z0-9+/=]+(?: .*)?$"
)
DROPIN_NAME = "crowfeed.conf"
DROPIN_BODY = (
    "# CrowFeed operator-only SSH. Password login stays off.\n"
    "PasswordAuthentication no\n"
    "KbdInteractiveAuthentication no\n"
    "ChallengeResponseAuthentication no\n"
    "PubkeyAuthentication yes\n"
    "PermitRootLogin no\n"
)


def store_path() -> Path:
    override = os.environ.get("CROWFEED_SSH_STORE", "").strip()
    if override:
        return Path(override)
    return REPO_ROOT / "logs" / "ssh_access.json"


def dropin_store_path() -> Path:
    override = os.environ.get("CROWFEED_SSH_DROPIN", "").strip()
    if override:
        return Path(override)
    return REPO_ROOT / "logs" / DROPIN_NAME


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


def looks_like_private_key(text: str) -> bool:
    raw = str(text or "")
    upper = raw.upper()
    return "PRIVATE KEY" in upper or raw.strip().startswith("-----BEGIN")


def validate_public_key(public_key) -> str:
    text = str(public_key or "").strip()
    if looks_like_private_key(text):
        raise ValueError("Send the SSH public key, not the private key")
    if not PUBLIC_KEY_RE.match(text):
        raise ValueError("SSH public key must be one OpenSSH line")
    return text


def _sshd_setting(name: str) -> str | None:
    files = [Path("/etc/ssh/sshd_config")]
    dropin_dir = Path("/etc/ssh/sshd_config.d")
    if dropin_dir.is_dir():
        files.extend(sorted(dropin_dir.glob("*.conf")))
    value = None
    needle = name.lower()
    for path in files:
        try:
            lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            continue
        for line in lines:
            stripped = line.strip()
            if not stripped or stripped.startswith("#"):
                continue
            parts = stripped.split(None, 1)
            if len(parts) == 2 and parts[0].lower() == needle:
                value = parts[1].strip().lower()
    return value


def _authorized_key_count() -> int:
    path = Path.home() / ".ssh" / "authorized_keys"
    try:
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return 0
    return sum(1 for line in lines if line.strip() and not line.strip().startswith("#"))


def public_status(mock: bool | None = None) -> dict:
    mock_mode = using_mock(mock)
    stored = _read_store()
    if mock_mode:
        operator_only = bool(stored.get("operator_only"))
        return {
            "ok": True,
            "mode": "mock",
            "password_auth": not operator_only,
            "pubkey_auth": True,
            "operator_only": operator_only,
            "authorized_key_count": int(stored.get("authorized_key_count") or 0),
            "applied": bool(stored.get("applied")),
            "sshd_changed": False,
        }
    password_auth = _sshd_setting("passwordauthentication")
    pubkey_auth = _sshd_setting("pubkeyauthentication")
    password_on = password_auth not in {"no"}
    pubkey_on = pubkey_auth not in {"no"}
    count = _authorized_key_count()
    operator_only = (not password_on) and pubkey_on and count > 0
    return {
        "ok": True,
        "mode": "pi",
        "password_auth": password_on,
        "pubkey_auth": pubkey_on,
        "operator_only": operator_only,
        "authorized_key_count": count,
        "applied": operator_only,
        "sshd_changed": (Path("/etc/ssh/sshd_config.d") / DROPIN_NAME).is_file(),
    }


def apply_operator_only(mock: bool | None = None) -> dict:
    mock_mode = using_mock(mock)
    stored = _read_store()
    if mock_mode:
        stored.update(
            {
                "operator_only": True,
                "applied": True,
                "mode": "mock",
                "sshd_changed": False,
                "authorized_key_count": int(stored.get("authorized_key_count") or 0),
            }
        )
        _write_private(store_path(), stored)
        return public_status(mock=True)

    _write_private(dropin_store_path(), DROPIN_BODY)
    target = Path("/etc/ssh/sshd_config.d") / DROPIN_NAME
    try:
        target.write_text(DROPIN_BODY, encoding="utf-8")
        os.chmod(target, stat.S_IRUSR | stat.S_IWUSR | stat.S_IRGRP | stat.S_IROTH)
    except OSError as exc:
        raise RuntimeError(
            "Could not write sshd config. Run the SSH setup CLI with sudo on the Pi."
        ) from exc
    reload = subprocess.run(
        ["systemctl", "reload", "ssh"],
        capture_output=True,
        text=True,
        timeout=20,
    )
    if reload.returncode != 0:
        reload = subprocess.run(
            ["systemctl", "reload", "sshd"],
            capture_output=True,
            text=True,
            timeout=20,
        )
    if reload.returncode != 0:
        detail = redact((reload.stderr or reload.stdout or "sshd reload failed").strip(), ())
        raise RuntimeError(detail or "sshd reload failed")
    stored.update({"operator_only": True, "applied": True, "mode": "pi", "sshd_changed": True})
    _write_private(store_path(), stored)
    return public_status(mock=False)


def add_authorized_key(public_key, mock: bool | None = None) -> dict:
    key = validate_public_key(public_key)
    mock_mode = using_mock(mock)
    stored = _read_store()
    if mock_mode:
        keys = list(stored.get("public_keys") or [])
        if key not in keys:
            keys.append(key)
        stored["public_keys"] = keys
        stored["authorized_key_count"] = len(keys)
        stored.setdefault("operator_only", False)
        stored.setdefault("applied", False)
        stored["mode"] = "mock"
        _write_private(store_path(), stored)
        return public_status(mock=True)

    ssh_dir = Path.home() / ".ssh"
    ssh_dir.mkdir(mode=0o700, exist_ok=True)
    auth = ssh_dir / "authorized_keys"
    existing = ""
    if auth.is_file():
        existing = auth.read_text(encoding="utf-8", errors="replace")
    lines = [line.strip() for line in existing.splitlines() if line.strip()]
    if key not in lines:
        with auth.open("a", encoding="utf-8") as handle:
            if existing and not existing.endswith("\n"):
                handle.write("\n")
            handle.write(key + "\n")
    try:
        os.chmod(ssh_dir, stat.S_IRWXU)
        os.chmod(auth, stat.S_IRUSR | stat.S_IWUSR)
    except OSError:
        pass
    return public_status(mock=False)
