"""Pi-only hardware smoke test. Skips automatically when not on a Raspberry Pi."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))


def is_raspberry_pi() -> bool:
    model_path = Path("/proc/device-tree/model")
    try:
        text = model_path.read_text(encoding="utf-8", errors="ignore").lower()
    except OSError:
        return False
    return "raspberry pi" in text


def main() -> int:
    if not is_raspberry_pi():
        print("SKIP: not a Raspberry Pi")
        return 0

    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    devices = None
    try:
        from hardware import create_hardware
        from pi.button_servo import PiButton, PiServoBank
        from config import load_config

        cfg = load_config()
        cfg["backend"] = "pi"
        devices = create_hardware(cfg, mock=False)
        check("pi button", isinstance(devices.button, PiButton), type(devices.button).__name__)
        check("pi servo", isinstance(devices.servo, PiServoBank), type(devices.servo).__name__)
        check("display present", devices.display is not None)
        check("audio present", devices.audio is not None)
        check("camera present", devices.camera is not None)
        cameras = getattr(devices, "cameras", None) or [devices.camera]
        check("camera sources", len(cameras) >= 1, str(len(cameras)))
        check("mic present", devices.mic is not None)

        idle_grid = [
            ["peanuts", "blueberries", "grapes"],
            ["mealworms", "peanuts", "blueberries"],
            ["grapes", "mealworms", "peanuts"],
        ]
        stock = {"peanuts": 5, "blueberries": 5, "grapes": 5, "mealworms": 5}
        devices.display.show_idle(idle_grid, stock, False)
        devices.keys.poll()
        devices.audio.play("busy")
        devices.audio.stop("busy")

        frames = devices.camera.frames()
        jpeg = next(frames)
        check("camera jpeg", isinstance(jpeg, (bytes, bytearray)) and jpeg[:2] == b"\xff\xd8", repr(jpeg[:8]))

        chunks = devices.mic.chunks()
        chunk = next(chunks)
        check("mic chunk", isinstance(chunk, (bytes, bytearray)) and len(chunk) > 0, str(type(chunk)))

        pressed = devices.button.poll_press()
        check("button poll returns bool", isinstance(pressed, bool), str(pressed))
    except Exception as exc:
        failures.append(f"exception: {exc}")
    finally:
        if devices is not None:
            for name in ("display", "audio", "mic", "button", "servo"):
                closer = getattr(getattr(devices, name, None), "close", None)
                if callable(closer):
                    try:
                        closer()
                    except Exception as exc:
                        failures.append(f"{name} close failed: {exc}")
            cameras = getattr(devices, "cameras", None) or [getattr(devices, "camera", None)]
            for index, camera in enumerate(cameras):
                closer = getattr(camera, "close", None)
                if callable(closer):
                    try:
                        closer()
                    except Exception as exc:
                        failures.append(f"camera {index} close failed: {exc}")

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
