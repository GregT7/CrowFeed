"""Combine a recording's tracks into one MP4, on request or after each recording."""

from __future__ import annotations

import os
import sys
import tempfile
import time
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
os.environ.setdefault("CROWFEED_HEADLESS", "1")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))
sys.path.insert(0, str(ROOT / "test"))

from live_view.combine import avi_summary, ffmpeg_command, ffmpeg_path, plan_tracks  # noqa: E402
from live_view.server import create_app, shutdown_app  # noqa: E402
from mocks.audio import MockAudio  # noqa: E402
from mocks.camera import MockCamera  # noqa: E402
from mocks.display import MockDisplay  # noqa: E402
from mocks.mic import MockMic  # noqa: E402


def record(client) -> str:
    folder = client.post("/recordings/start").get_json()["folder"]
    time.sleep(1.2)
    client.post("/recordings/stop")
    return folder


def wait_done(client, folder: str) -> dict:
    deadline = time.time() + 60
    while True:
        status = client.get(f"/recordings/{folder}/combine").get_json()
        if status["state"] != "working" or time.time() > deadline:
            return status
        time.sleep(0.1)


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        display = MockDisplay({"headless": True, "display_width": 320, "display_height": 240}, headless=True)
        display.show_idle([["peanuts"] * 3] * 3, {"peanuts": 5}, False)
        audio = MockAudio({"mute": False})
        app = create_app(
            camera=MockCamera(width=160, height=120, fps=10),
            mic=MockMic(sample_rate=16000, chunk_ms=40),
            recordings_dir=root / "recordings",
            log_path=root / "events.jsonl",
            display=display,
            audio=audio,
        )
        client = app.test_client()
        try:
            folder = record(client)
            listed = client.get("/recordings").get_json()["folders"][0]
            check("folder lists its sources", listed["sources"] == ["camera", "screen", "mic", "speaker"], str(listed))
            check("nothing combined yet", client.get(f"/recordings/{folder}/combine").get_json()["state"] == "none")
            check("no combined file yet", client.get(f"/recordings/{folder}/combine/file").status_code == 404)
            for bad in (["mic"], ["logs"], []):
                reply = client.post("/recordings/combine", json={"folder": folder, "sources": bad})
                check(f"rejects {bad}", reply.status_code == 400, str(reply.status_code))

            recorder = app.config["CROWFEED_RECORDER"]
            directory = root / "recordings" / folder
            frames, width, height = avi_summary(directory / "camera.avi")
            check("reads the AVI header", frames > 0 and (width, height) == (160, 120), str((frames, width, height)))
            meta = recorder._read_meta(directory)
            tracks = plan_tracks(directory, meta, ["camera", "screen", "mic", "speaker"])
            check("plans every track", [t["source"] for t in tracks] == ["camera", "screen", "mic", "speaker"])
            command = " ".join(ffmpeg_command("ffmpeg", tracks, directory / "out.mp4"))
            check("overlays the screen and mixes audio", "overlay" in command and "amix" in command, command)

            check("auto combine starts off", client.get("/recordings/combine/settings").get_json()["enabled"] is False)
            saved = client.put("/recordings/combine/settings", json={"enabled": True, "sources": ["screen", "mic"]})
            check("saves auto combine", saved.get_json()["sources"] == ["screen", "mic"], str(saved.get_json()))

            if ffmpeg_path():
                reply = client.post("/recordings/combine", json={"folder": folder, "sources": ["camera", "screen", "mic"]})
                check("starts combining", reply.status_code == 200, str(reply.get_json()))
                status = wait_done(client, folder)
                check("combines", status["state"] == "done" and status["file"] == "combined.mp4", str(status))
                with client.get(f"/recordings/{folder}/combine/file") as response:
                    check("serves an MP4", response.data[4:8] == b"ftyp")
                renamed = client.post(
                    "/recordings/rename_file", json={"folder": folder, "file": "combined.mp4", "name": "both.mp4"}
                )
                check("renames the combined video", renamed.status_code == 200)
                check("keeps the renamed video", client.get(f"/recordings/{folder}/combine").get_json()["file"] == "both.mp4")

                second = record(client)
                status = wait_done(client, second)
                check("auto combines after recording", status["state"] == "done", str(status))
                check("auto combine uses saved sources", status["sources"] == ["screen", "mic"], str(status))
            else:
                print("ffmpeg is missing; skipped encoding")
                reply = client.post("/recordings/combine", json={"folder": folder, "sources": ["camera"]})
                check("explains missing ffmpeg", reply.status_code == 503)
        finally:
            shutdown_app(app)
            display.close()
            audio.close()

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
