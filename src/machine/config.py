"""Load and save editable CrowFeed settings in the SQLite database.

Run `python src/machine/config.py` to print them, or pass key=value pairs to change them.
"""

from __future__ import annotations

import argparse
import copy
import json
import math
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_DB_PATH = REPO_ROOT / "data" / "crowfeed.sqlite"
# Older installs kept settings here. They are imported once into an empty table.
LEGACY_CONFIG_PATH = REPO_ROOT / "config.json"

KNOWN_FOODS = ("peanuts", "blueberries", "grapes", "mealworms")
BUTTON_ACTIONS = ("none", "pay", "slot")
PLAY_FLAGS = ("play_start", "play_count", "play_end")
SOUND_FLAGS = (
    "sound_start",
    "sound_count",
    "sound_spin",
    "sound_column_stop",
    "sound_win",
    "sound_lose",
    "sound_drop",
    "sound_busy",
    "sound_out_of_food",
    "sound_end",
)
SETTINGS_KEYS = (
    "win_rate",
    "foods",
    "win_vertical",
    "win_horizontal",
    "win_diagonal",
    "total_reward_cutoff",
    "roll_limit",
    "button_action",
    "pay_food",
    *PLAY_FLAGS,
    *SOUND_FLAGS,
)

# Game fields a named preset fills. Display, debounce, mute, and winning
# rules stay as the operator last saved them.
GAME_DEFAULTS = {
    "win_rate": 75,
    "total_reward_cutoff": 40,
    "roll_limit": 10,
    "spin_ms": 7000,
    "column_stop_gap_ms": 2000,
    "result_pause_ms": 2000,
    "win_highlight_ms": 6000,
    "win_popup_ms": 10000,
    "pay_food": "peanuts",
}
SHORT_SLOT_TIMINGS = {
    "spin_ms": 2500,
    "column_stop_gap_ms": 700,
    "result_pause_ms": 700,
    "win_highlight_ms": 2000,
    "win_popup_ms": 3000,
}
PRESET_NAMES = ("tray", "button_pay", "short_slot", "full")
MAPPED_KEYS = (
    "button_action",
    "foods",
    "pay_food",
    "win_rate",
    "spin_ms",
    "column_stop_gap_ms",
    "result_pause_ms",
    "win_highlight_ms",
    "win_popup_ms",
    "roll_limit",
    "total_reward_cutoff",
    *PLAY_FLAGS,
    *SOUND_FLAGS,
)


def _sounds(*on: str) -> dict:
    enabled = set(on)
    return {key: key in enabled for key in SOUND_FLAGS}


PRESET_MAPS = {
    "tray": {
        **GAME_DEFAULTS,
        "button_action": "none",
        "foods": ["peanuts"],
        **{key: False for key in PLAY_FLAGS},
        **_sounds("sound_drop", "sound_out_of_food"),
    },
    "button_pay": {
        **GAME_DEFAULTS,
        "button_action": "pay",
        "foods": ["peanuts"],
        "win_rate": 100,
        "spin_ms": 0,
        **{key: False for key in PLAY_FLAGS},
        **_sounds("sound_drop", "sound_busy", "sound_out_of_food"),
    },
    "short_slot": {
        **GAME_DEFAULTS,
        **SHORT_SLOT_TIMINGS,
        "button_action": "slot",
        "foods": ["peanuts"],
        "win_rate": 100,
        **{key: False for key in PLAY_FLAGS},
        **_sounds(
            "sound_spin",
            "sound_column_stop",
            "sound_win",
            "sound_drop",
            "sound_busy",
            "sound_out_of_food",
        ),
    },
    "full": {
        **GAME_DEFAULTS,
        "button_action": "slot",
        **{key: True for key in PLAY_FLAGS},
        **{key: True for key in SOUND_FLAGS},
    },
}

# Machine settings the app can also change: key -> (default, lowest, highest).
MACHINE_SETTINGS = {
    "starting_stock": (10, 1, 1000),
    "display_width": (1024, 640, 3840),
    "display_height": (600, 400, 2160),
    "spin_ms": (7000, 0, 30000),
    "column_stop_gap_ms": (2000, 0, 10000),
    "result_pause_ms": (2000, 0, 30000),
    "win_highlight_ms": (6000, 0, 60000),
    "win_popup_ms": (10000, 0, 60000),
    "debounce_ms": (50, 0, 1000),
}


# What a new database starts with.
DEFAULTS = {
    "win_rate": 75,
    "total_reward_cutoff": 40,
    "roll_limit": 10,
    "starting_stock": 10,
    "foods": list(KNOWN_FOODS),
    "win_vertical": True,
    "win_horizontal": True,
    "win_diagonal": False,
    "button_gpio": 17,
    "servo_gpio": {"peanuts": 12, "blueberries": 13, "grapes": 16, "mealworms": 20},
    "display_width": 1024,
    "display_height": 600,
    "flask_host": "0.0.0.0",
    "flask_port": 5000,
    "log_path": "logs/events.jsonl",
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
    **{key: True for key in PLAY_FLAGS},
    **{key: True for key in SOUND_FLAGS},
}


def default_config() -> dict:
    return copy.deepcopy(DEFAULTS)


def _open(db_path):
    from store.sqlite_store import Store

    return Store(DEFAULT_DB_PATH if db_path is None else db_path)


def _legacy_config() -> dict:
    if not LEGACY_CONFIG_PATH.is_file():
        return {}
    data = json.loads(LEGACY_CONFIG_PATH.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError(f"Config at {LEGACY_CONFIG_PATH} must be a JSON object")
    data.pop("db_path", None)
    return data


def load_config(db_path=None) -> dict:
    """Read settings from data/crowfeed.sqlite, or from another database.

    Settings the database lacks are filled in from the defaults and saved.
    """
    store = _open(db_path)
    try:
        saved = store.read_settings()
        if not saved and db_path is None:
            saved = _legacy_config()
            store.write_settings(saved)
        missing = {key: value for key, value in default_config().items() if key not in saved}
        if missing:
            store.write_settings(missing)
        return {**default_config(), **saved}
    finally:
        store.close()


def save_config(data: dict, db_path=None) -> None:
    """Save settings so the next boot uses them. Keys left out keep their values."""
    store = _open(db_path)
    try:
        store.write_settings(data)
    finally:
        store.close()


def operator_settings(config: dict) -> dict:
    """The settings the phone app reads and writes."""
    foods = config.get("foods") or list(KNOWN_FOODS)
    settings = {
        "win_rate": _as_number(config.get("win_rate", 75)),
        "foods": [food for food in KNOWN_FOODS if food in foods],
        "win_vertical": bool(config.get("win_vertical", True)),
        "win_horizontal": bool(config.get("win_horizontal", True)),
        "win_diagonal": bool(config.get("win_diagonal", False)),
        "total_reward_cutoff": int(config.get("total_reward_cutoff", 40)),
        "roll_limit": int(config.get("roll_limit", 10)),
        "button_action": str(config.get("button_action", "slot")),
        "pay_food": str(config.get("pay_food", "peanuts")),
        **{key: bool(config.get(key, True)) for key in PLAY_FLAGS},
        **{key: bool(config.get(key, True)) for key in SOUND_FLAGS},
        **{key: int(config.get(key, default)) for key, (default, _, _) in MACHINE_SETTINGS.items()},
        "mute": bool(config.get("mute", False)),
    }
    settings["mode"] = match_mode(settings)
    return settings


def normalize_settings(payload, current: dict | None = None) -> dict:
    """Validate a settings object from the app. Missing keys keep current values."""
    if not isinstance(payload, dict):
        raise ValueError("settings must be a JSON object")
    base = operator_settings(current or {})
    merged = dict(base)
    for key in SETTINGS_KEYS:
        if key in payload:
            merged[key] = payload[key]

    try:
        win_rate = float(merged["win_rate"])
    except (TypeError, ValueError) as exc:
        raise ValueError("win_rate must be a number from 0 to 100") from exc
    if win_rate < 0 or win_rate > 100:
        raise ValueError("win_rate must be a number from 0 to 100")

    foods = merged["foods"]
    if not isinstance(foods, (list, tuple)):
        raise ValueError("foods must be a list")
    chosen = []
    for food in foods:
        name = str(food)
        if name not in KNOWN_FOODS:
            raise ValueError(f"unknown food: {name}")
        if name not in chosen:
            chosen.append(name)
    chosen = [food for food in KNOWN_FOODS if food in chosen]
    if len(chosen) < 1:
        raise ValueError("pick at least one food")

    vertical = _as_bool(merged["win_vertical"], "win_vertical")
    horizontal = _as_bool(merged["win_horizontal"], "win_horizontal")
    diagonal = _as_bool(merged["win_diagonal"], "win_diagonal")
    if not (vertical or horizontal or diagonal):
        raise ValueError("pick at least one winning rule")

    try:
        cutoff = int(merged["total_reward_cutoff"])
        roll_limit = int(merged["roll_limit"])
    except (TypeError, ValueError) as exc:
        raise ValueError("total_reward_cutoff and roll_limit must be whole numbers") from exc
    if cutoff < 1:
        raise ValueError("total_reward_cutoff must be at least 1")
    if roll_limit < 1:
        raise ValueError("roll_limit must be at least 1")

    button_action = str(merged.get("button_action", "slot"))
    if button_action not in BUTTON_ACTIONS:
        raise ValueError("button_action must be none, pay, or slot")
    pay_food = str(merged.get("pay_food", "peanuts"))
    if pay_food not in KNOWN_FOODS:
        raise ValueError(f"unknown food: {pay_food}")

    flags = {}
    for key in (*PLAY_FLAGS, *SOUND_FLAGS):
        flags[key] = _as_bool(merged.get(key, True), key)

    saved = {
        "win_rate": _as_number(win_rate),
        "foods": chosen,
        "win_vertical": vertical,
        "win_horizontal": horizontal,
        "win_diagonal": diagonal,
        "total_reward_cutoff": cutoff,
        "roll_limit": roll_limit,
        "button_action": button_action,
        "pay_food": pay_food,
        **flags,
        **{key: _machine_setting(key, payload, base) for key in MACHINE_SETTINGS},
        "mute": _as_bool(payload.get("mute", base["mute"]), "mute"),
    }
    saved["mode"] = match_mode(saved)
    return saved


def _machine_setting(key: str, payload: dict, base: dict) -> int:
    if key not in payload:
        return base[key]
    _, low, high = MACHINE_SETTINGS[key]
    value = payload[key]
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        raise ValueError(f"{key} must be a number")
    value = int(round(value))
    # A value already in use stays valid even when it sits outside the range.
    if value != base[key] and not low <= value <= high:
        raise ValueError(f"{key} must be from {low} to {high}")
    return value


def _as_number(value):
    number = float(value)
    if number == int(number):
        return int(number)
    return number


def _as_bool(value, name: str) -> bool:
    if isinstance(value, bool):
        return value
    raise ValueError(f"{name} must be true or false")


def match_mode(settings: dict) -> str:
    """Name the preset this snapshot still matches, or custom."""
    for name in ("tray", "button_pay", "short_slot"):
        if _preset_matches(settings, PRESET_MAPS[name], ignore_foods=False):
            return name
    if _preset_matches(settings, PRESET_MAPS["full"], ignore_foods=True):
        return "full"
    return "custom"


def apply_preset(settings: dict, mode: str) -> dict:
    """Fill mapped fields from a named preset. Full keeps the saved foods."""
    if mode not in PRESET_MAPS:
        raise ValueError(f"unknown preset: {mode}")
    filled = dict(settings)
    mapped = PRESET_MAPS[mode]
    for key, value in mapped.items():
        if key == "foods":
            filled[key] = list(value)
        else:
            filled[key] = value
    if mode == "full":
        filled["foods"] = list(settings.get("foods") or list(KNOWN_FOODS))
    filled["mode"] = mode if match_mode(filled) == mode else match_mode(filled)
    return filled


def _preset_matches(settings: dict, preset: dict, ignore_foods: bool) -> bool:
    for key in MAPPED_KEYS:
        if ignore_foods and key == "foods":
            continue
        if key == "pay_food" and preset.get("button_action") == "slot":
            continue
        if key not in preset:
            continue
        left = settings.get(key)
        right = preset[key]
        if key == "foods":
            left = [food for food in KNOWN_FOODS if food in (left or [])]
            right = [food for food in KNOWN_FOODS if food in right]
        elif key == "win_rate":
            try:
                if float(left) != float(right):
                    return False
            except (TypeError, ValueError):
                return False
            continue
        if left != right:
            return False
    return True


def _parse_edits(texts, config: dict) -> dict:
    """Turn key=value pairs into settings. servo_gpio.peanuts=12 edits one entry."""
    edits = {}
    for text in texts:
        key, sep, raw = text.partition("=")
        key, _, entry = key.strip().partition(".")
        if not sep or not key:
            raise ValueError(f"expected key=value, got {text!r}")
        if key == "db_path":
            raise ValueError("choose the database with --db")
        try:
            value = json.loads(raw)
        except json.JSONDecodeError:
            value = raw
        if entry:
            group = edits.get(key, config.get(key))
            if not isinstance(group, dict):
                raise ValueError(f"{key} has no entries")
            value = {**group, entry: value}
        edits[key] = value
    return edits


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="Show or change CrowFeed settings in the SQLite database.")
    parser.add_argument("edits", nargs="*", metavar="KEY=VALUE", help="For example audio_device=plughw:2,0")
    parser.add_argument("--db", default=None, help=f"SQLite database. Default: {DEFAULT_DB_PATH}")
    args = parser.parse_args(argv)
    config = load_config(args.db)
    try:
        edits = _parse_edits(args.edits, config)
        checked = {k: v for k, v in edits.items() if k in (*SETTINGS_KEYS, *MACHINE_SETTINGS, "mute")}
        if checked:
            clean = normalize_settings(checked, config)
            edits.update({key: clean[key] for key in checked})
    except ValueError as exc:
        print(exc, file=sys.stderr)
        return 1
    if edits:
        save_config(edits, args.db)
        config = load_config(args.db)
    print(json.dumps(config, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
