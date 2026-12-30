"""TP-07/TP-14: config.json is editable and load_config reads it."""

from __future__ import annotations

import json
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

from config import DEFAULT_CONFIG_PATH, load_config  # noqa: E402
from slot_game.slot import FOODS  # noqa: E402

REQUIRED_KEYS = {
    "win_rate": 75,
    "total_reward_cutoff": 40,
    "roll_limit": 10,
    "starting_stock": 10,
    "foods": ["peanuts", "blueberries", "grapes", "mealworms"],
    "win_vertical": True,
    "win_horizontal": True,
    "win_diagonal": False,
    "button_gpio": 17,
    "servo_gpio": {
        "peanuts": 12,
        "blueberries": 13,
        "grapes": 16,
        "mealworms": 20,
    },
    "display_width": 1024,
    "display_height": 600,
    "flask_host": "0.0.0.0",
    "flask_port": 5000,
    "log_path": "logs/events.jsonl",
    "db_path": "data/crowfeed.sqlite",
    "spin_ms": 7000,
    "column_stop_gap_ms": 2000,
    "result_pause_ms": 2000,
    "win_highlight_ms": 6000,
    "win_popup_ms": 10000,
    "mute": False,
    "debounce_ms": 50,
    "backend": "auto",
    "button_action": "slot",
    "pay_food": "peanuts",
    "play_start": True,
    "play_count": True,
    "play_end": True,
    "sound_start": True,
    "sound_count": True,
    "sound_spin": True,
    "sound_column_stop": True,
    "sound_win": True,
    "sound_lose": True,
    "sound_drop": True,
    "sound_busy": True,
    "sound_out_of_food": True,
    "sound_end": True,
}


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    check("default path exists", DEFAULT_CONFIG_PATH.is_file(), str(DEFAULT_CONFIG_PATH))
    cfg = load_config()
    check("load_config returns dict", isinstance(cfg, dict))

    for key, expected in REQUIRED_KEYS.items():
        check(f"key {key}", key in cfg, "missing")
        if key in cfg:
            check(f"value {key}", cfg[key] == expected, f"got {cfg[key]!r}")

    check("FOODS match config", tuple(cfg.get("foods", [])) == FOODS)

    with tempfile.TemporaryDirectory() as tmp:
        edited = Path(tmp) / "config.json"
        data = dict(cfg)
        data["win_rate"] = 0
        data["total_reward_cutoff"] = 2
        edited.write_text(json.dumps(data), encoding="utf-8")
        loaded = load_config(edited)
        check("edited win_rate", loaded["win_rate"] == 0, str(loaded["win_rate"]))
        check(
            "edited total_reward_cutoff",
            loaded["total_reward_cutoff"] == 2,
            str(loaded["total_reward_cutoff"]),
        )

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
