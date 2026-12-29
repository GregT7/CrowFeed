"""Set the hotspot or operator-only SSH from the Pi. Does not print secrets."""

from __future__ import annotations

import argparse
import getpass
import json
import os
import sys
from pathlib import Path

MACHINE = Path(__file__).resolve().parents[1]
if str(MACHINE) not in sys.path:
    sys.path.insert(0, str(MACHINE))

from hardware import wants_mocks  # noqa: E402
from network import hotspot, ssh_access  # noqa: E402


def _password_from_env_or_prompt() -> str:
    env = os.environ.get("CROWFEED_WIFI_PASSWORD")
    if env:
        return env
    return getpass.getpass("Wi-Fi password: ")


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="CrowFeed hotspot and operator-only SSH setup.",
    )
    parser.add_argument(
        "action",
        choices=("hotspot", "ssh", "status"),
        help="hotspot writes SSID/password, ssh turns on operator-only login, status reports both.",
    )
    parser.add_argument("--ssid", default=hotspot.DEFAULT_SSID, help="Hotspot SSID.")
    parser.add_argument(
        "--mock",
        action="store_true",
        help="Write local status files and leave this computer's Wi-Fi and SSH unchanged.",
    )
    parser.add_argument(
        "--public-key",
        default="",
        help="Optional operator SSH public key line to install.",
    )
    return parser


def main(argv=None) -> int:
    args = build_parser().parse_args(argv)
    mock = True if args.mock else wants_mocks({})
    try:
        if args.action == "hotspot":
            password = _password_from_env_or_prompt()
            status = hotspot.apply_hotspot(args.ssid, password, mock=mock)
            print(json.dumps(status, indent=2))
            return 0
        if args.action == "ssh":
            status = ssh_access.apply_operator_only(mock=mock)
            if args.public_key:
                status = ssh_access.add_authorized_key(args.public_key, mock=mock)
            print(json.dumps(status, indent=2))
            return 0
        print(
            json.dumps(
                {
                    "hotspot": hotspot.public_status(mock=mock),
                    "ssh": ssh_access.public_status(mock=mock),
                },
                indent=2,
            )
        )
        return 0
    except Exception as exc:
        print(hotspot.safe_error(exc), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
