"""Non-interactive health checks for the MVP parts.

The slot app already holds the devices, so these checks read the running
hardware. They do not wait for a button press, play a cue, redraw the
screen, or move the servo.
"""

from __future__ import annotations

PARTS = ("display", "speaker", "button", "camera", "mic", "servo", "pi")

_BUSY_MARKERS = (
    "busy",
    "in use",
    "already open",
    "already in use",
    "resource busy",
    "device or resource busy",
)


def check_parts(hub, hardware=None) -> dict:
    """Return each MVP part with ok true/false and a short detail."""
    devices = hardware
    parts = [
        _guard("display", lambda: _check_display(devices)),
        _guard("speaker", lambda: _check_speaker(devices)),
        _guard("button", lambda: _check_button(devices)),
        _guard("camera", lambda: _check_camera(hub)),
        _guard("mic", lambda: _check_mic(hub)),
        _guard("servo", lambda: _check_servo(devices)),
        _guard("pi", _check_pi),
    ]
    return {"ok": all(item["ok"] for item in parts), "parts": parts}


def _result(name: str, ok: bool, detail: str) -> dict:
    text = " ".join(str(detail).split())
    if len(text) > 120:
        text = text[:117] + "..."
    return {"name": name, "ok": bool(ok), "detail": text}


def _guard(name: str, check) -> dict:
    try:
        return check()
    except Exception as exc:
        return _result(name, False, _fail_detail(exc))


def _fail_detail(exc: Exception) -> str:
    text = str(exc).strip() or exc.__class__.__name__
    lowered = text.lower()
    if any(marker in lowered for marker in _BUSY_MARKERS):
        return "busy"
    return text


def _device(hardware, *names):
    if hardware is None:
        return None
    for name in names:
        device = getattr(hardware, name, None)
        if device is not None:
            return device
    return None


def _closed(device) -> bool:
    return bool(getattr(device, "_closed", False))


def _check_display(hardware) -> dict:
    display = _device(hardware, "display")
    if display is None:
        return _result("display", False, "not attached")
    if _closed(display):
        return _result("display", False, "closed")
    surface = getattr(display, "last_surface", None)
    screen = getattr(display, "_screen", None)
    if surface is None and screen is None:
        return _result("display", False, "no screen")
    width = getattr(display, "width", None)
    height = getattr(display, "height", None)
    if width and height:
        return _result("display", True, f"screen open {width}x{height}")
    return _result("display", True, "screen open")


def _check_speaker(hardware) -> dict:
    audio = _device(hardware, "audio", "speaker")
    if audio is None:
        return _result("speaker", False, "not attached")
    if _closed(audio):
        return _result("speaker", False, "closed")
    muted = bool(getattr(audio, "muted", False))
    mixer = getattr(audio, "_mixer_ready", None)
    device = getattr(audio, "device", None)
    if device and mixer is False:
        try:
            import shutil

            if not shutil.which("aplay"):
                return _result("speaker", False, "no aplay or mixer")
        except Exception as exc:
            return _result("speaker", False, _fail_detail(exc))
    if muted:
        return _result("speaker", True, "audio ready, muted")
    return _result("speaker", True, "audio ready")


def _check_button(hardware) -> dict:
    button = _device(hardware, "button")
    if button is None:
        return _result("button", False, "not attached")
    if _closed(button):
        return _result("button", False, "closed")
    raw = getattr(button, "_button", None)
    if raw is not None:
        _ = bool(raw.is_pressed)
        return _result("button", True, "GPIO readable")
    return _result("button", True, "button ready")


def _check_camera(hub) -> dict:
    if hub is None or hub.stopped():
        return _result("camera", False, "live view stopped")
    jpeg, _timestamp, frame_id = hub.wait_frame(0, timeout=1.0)
    if not jpeg or frame_id == 0:
        camera = getattr(hub, "camera", None)
        if camera is not None and _closed(camera):
            return _result("camera", False, "closed")
        return _result("camera", False, "no JPEG")
    if jpeg[:2] != b"\xff\xd8":
        return _result("camera", False, "not a JPEG")
    return _result("camera", True, "camera working")


def _check_mic(hub) -> dict:
    if hub is None or hub.stopped():
        return _result("mic", False, "live view stopped")
    chunk, _timestamp, audio_id, _seq = hub.wait_audio(0, timeout=1.0)
    if not chunk or audio_id == 0:
        mic = getattr(hub, "mic", None)
        if mic is not None and _closed(mic):
            return _result("mic", False, "closed")
        return _result("mic", False, "no samples")
    if len(chunk) < 2:
        return _result("mic", False, "empty chunk")
    return _result("mic", True, "mic working")


def _check_servo(hardware) -> dict:
    servo = _device(hardware, "servo")
    if servo is None:
        return _result("servo", False, "not attached")
    if _closed(servo):
        return _result("servo", False, "closed")
    raw = getattr(servo, "_servo", None)
    if raw is not None:
        return _result("servo", True, "PWM open")
    return _result("servo", True, "servo ready")


def _check_pi() -> dict:
    from store.stats import read_stats

    sample = read_stats()
    host = sample.get("hostname") or "pi"
    temp = sample.get("temperature_c")
    memory = sample.get("free_memory_bytes")
    bits = [str(host)]
    if isinstance(temp, (int, float)):
        bits.append(f"{temp:.1f} C")
    if isinstance(memory, (int, float)):
        bits.append(f"{int(memory / (1024 * 1024))} MB free")
    return _result("pi", True, ", ".join(bits))
