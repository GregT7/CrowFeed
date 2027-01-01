"""Interactive part tests started from the phone Health screen."""

from __future__ import annotations

import base64
import io
import random
import time
import wave

from live_view.parts import PARTS, _check_pi, _device


MIC_SECONDS = 2.0
BUTTON_SECONDS = 10.0
CAMERA_SECONDS = 4.0


def run_part_test(part: str, hub, hardware=None, display=None, audio=None, restore=None, mock: bool = False) -> dict:
    """Run one operator-facing check and return a JSON-ready result."""
    name = str(part or "").strip().lower()
    if name not in PARTS:
        raise ValueError(f"unknown part: {part}")
    runners = {
        "mic": lambda: _test_mic(hub),
        "speaker": lambda: _test_speaker(audio or _device(hardware, "audio", "speaker")),
        "pi": lambda: _test_pi(hardware),
        "button": lambda: _test_button(_device(hardware, "button"), mock=mock),
        "camera": lambda: _test_camera(hub),
        "display": lambda: _test_display(display or _device(hardware, "display")),
        "servo": lambda: _test_servo(_device(hardware, "servo")),
    }
    result = runners[name]()
    if callable(restore) and name == "display":
        delay = 8.0
        timer = __import__("threading").Timer(delay, restore)
        timer.daemon = True
        timer.start()
        result["hold_s"] = delay
    result["name"] = name
    return result


def _ok(detail: str, **extra) -> dict:
    payload = {"ok": True, "warn": False, "detail": detail}
    payload.update(extra)
    return payload


def _fail(detail: str, warn: bool = False, **extra) -> dict:
    payload = {"ok": False, "warn": bool(warn), "detail": detail}
    payload.update(extra)
    return payload


def _test_mic(hub) -> dict:
    if hub is None or hub.stopped():
        return _fail("live view stopped")
    rate = int(getattr(hub, "sample_rate", 16000) or 16000)
    need = int(rate * MIC_SECONDS) * 2
    collected = bytearray()
    last_id = 0
    deadline = time.time() + MIC_SECONDS + 1.5
    while len(collected) < need and time.time() < deadline:
        chunk, _ts, audio_id, _seq = hub.wait_audio(last_id, timeout=0.4, source="mic")
        if chunk and audio_id != last_id:
            collected.extend(chunk)
            last_id = audio_id
    if len(collected) < rate:
        return _fail("no microphone samples")
    wav = _wav_bytes(bytes(collected[:need] if len(collected) >= need else collected), rate)
    return _ok(
        "Play this clip on the phone speaker.",
        seconds=MIC_SECONDS,
        sample_rate=rate,
        wav_b64=base64.b64encode(wav).decode("ascii"),
    )


def _test_speaker(audio) -> dict:
    if audio is None:
        return _fail("speaker not attached")
    play = getattr(audio, "play", None)
    if not callable(play):
        return _fail("speaker cannot play")
    set_volume = getattr(audio, "set_volume", None)
    try:
        if callable(set_volume):
            set_volume(0.25)
        play("count")
        time.sleep(0.35)
        if callable(set_volume):
            set_volume(1.0)
        play("drop")
        time.sleep(0.45)
    except Exception as exc:
        return _fail(str(exc) or "speaker failed")
    finally:
        if callable(set_volume):
            try:
                set_volume(1.0)
            except Exception:
                pass
    return _ok("Played a quiet cue, then a louder one.")


def _test_pi(hardware) -> dict:
    report = _check_pi()
    attached = []
    for name in ("display", "audio", "button", "camera", "mic", "servo"):
        device = _device(hardware, name, "speaker" if name == "audio" else name)
        if device is not None and not bool(getattr(device, "_closed", False)):
            attached.append("speaker" if name == "audio" else name)
    cameras = getattr(hardware, "cameras", None) if hardware is not None else None
    camera_count = len(cameras) if cameras else (1 if _device(hardware, "camera") else 0)
    detail = report.get("detail") or "pi"
    extra = f"{len(attached)} parts open, {camera_count} camera{'s' if camera_count != 1 else ''}"
    return _ok(f"{detail}; {extra}", parts=attached, cameras=camera_count)


def _test_button(button, mock: bool = False) -> dict:
    if button is None:
        return _fail("button not attached")
    if mock:
        queue = getattr(button, "queue_press", None)
        if callable(queue):
            queue()
    deadline = time.time() + BUTTON_SECONDS
    while time.time() < deadline:
        poll = getattr(button, "poll_press", None)
        if callable(poll) and poll():
            return _ok("Button press detected.", pressed=True, seconds=BUTTON_SECONDS)
        time.sleep(0.03)
    return _fail("No button press in 10 seconds.", warn=True, pressed=False, seconds=BUTTON_SECONDS)


def _test_camera(hub) -> dict:
    if hub is None or hub.stopped():
        return _fail("live view stopped")
    jpeg, _ts, frame_id = hub.wait_frame(0, timeout=1.0)
    if not jpeg or frame_id == 0:
        return _fail("no camera frame")
    cameras = []
    for camera_id in getattr(hub, "camera_order", []) or []:
        cameras.append(camera_id)
    return _ok("Watch the camera stream on the phone.", seconds=CAMERA_SECONDS, cameras=cameras)


def _test_display(display) -> dict:
    if display is None:
        return _fail("display not attached")
    pin = f"{random.randint(0, 9999):04d}"
    show = getattr(display, "show_health_pin", None)
    if not callable(show):
        return _fail("display cannot show a PIN")
    show(pin)
    return _ok("Match this PIN on the machine screen.", pin=pin)


def _test_servo(servo) -> dict:
    if servo is None:
        return _fail("servo not attached")
    nudge = getattr(servo, "nudge", None)
    if not callable(nudge):
        return _fail("servo cannot nudge")
    if not nudge():
        return _fail("servo did not move")
    return _ok("Servos moved a little and returned.")


def _wav_bytes(pcm: bytes, sample_rate: int) -> bytes:
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(max(int(sample_rate), 1))
        handle.writeframes(pcm)
    return buffer.getvalue()
