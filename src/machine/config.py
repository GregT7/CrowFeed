"""Load editable CrowFeed configuration."""

from __future__ import annotations

import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_CONFIG_PATH = REPO_ROOT / "config.json"


def load_config(path=None) -> dict:
    """Load config.json from the repo root, or from an explicit path.

    CLI and environment overrides can be layered on later. This loader stays
    a simple JSON read so operators can edit win_rate and total_reward_cutoff
    without rewriting the slot app.
    """
    config_path = Path(path) if path is not None else DEFAULT_CONFIG_PATH
    with config_path.open(encoding="utf-8") as handle:
        data = json.load(handle)
    if not isinstance(data, dict):
        raise ValueError(f"Config at {config_path} must be a JSON object")
    return data
