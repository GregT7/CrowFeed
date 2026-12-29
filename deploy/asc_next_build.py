"""Ask App Store Connect for the next CrowFeed iOS build number.

Prints three lines and nothing secret:
  app_id=...
  version_name=...
  build_number=...
"""

from __future__ import annotations

import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

API = "https://api.appstoreconnect.apple.com"
BUNDLE_ID = "com.gregt7.crowfeed"


def _need(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        raise SystemExit(f"{name} is missing")
    return value


def _token() -> str:
    try:
        import jwt
    except ImportError as error:
        raise SystemExit("PyJWT is missing; the upload script installs it") from error

    key_id = _need("ASC_KEY_ID")
    issuer = _need("ASC_ISSUER_ID")
    key_path = Path(_need("ASC_KEY_PATH"))
    now = int(time.time())
    return jwt.encode(
        {
            "iss": issuer,
            "iat": now,
            "exp": now + 20 * 60,
            "aud": "appstoreconnect-v1",
        },
        key_path.read_text(encoding="utf-8"),
        algorithm="ES256",
        headers={"kid": key_id, "typ": "JWT"},
    )


def _get(path: str, token: str) -> dict:
    request = urllib.request.Request(
        API + path,
        headers={"Authorization": f"Bearer {token}", "Accept": "application/json"},
    )
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            return json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as error:
        body = error.read().decode("utf-8", errors="replace")
        raise SystemExit(f"App Store Connect returned {error.code} for {path}: {body}") from error


def _pages(path: str, token: str) -> list[dict]:
    items: list[dict] = []
    next_path = path
    while next_path:
        payload = _get(next_path, token)
        items.extend(payload.get("data") or [])
        nxt = (payload.get("links") or {}).get("next")
        if not nxt:
            break
        parsed = urllib.parse.urlparse(nxt)
        next_path = parsed.path + (f"?{parsed.query}" if parsed.query else "")
    return items


def _pubspec_version(root: Path) -> tuple[str, int]:
    text = (root / "src" / "mobile" / "pubspec.yaml").read_text(encoding="utf-8")
    for line in text.splitlines():
        if line.startswith("version:"):
            raw = line.split(":", 1)[1].strip()
            name, _, build = raw.partition("+")
            return name, int(build or "1")
    raise SystemExit("src/mobile/pubspec.yaml has no version")


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    version_name, pubspec_build = _pubspec_version(root)
    token = _token()
    query = urllib.parse.urlencode({"filter[bundleId]": BUNDLE_ID, "limit": "2"})
    apps = _pages(f"/v1/apps?{query}", token)
    if not apps:
        raise SystemExit(
            f"No App Store Connect app has bundle ID {BUNDLE_ID}. Create it first."
        )
    app_id = apps[0]["id"]
    builds = _pages(
        "/v1/builds?"
        + urllib.parse.urlencode(
            {"filter[app]": app_id, "limit": "200", "sort": "-version"}
        ),
        token,
    )
    highest = 0
    for build in builds:
        raw = str((build.get("attributes") or {}).get("version") or "0")
        try:
            highest = max(highest, int(raw.split(".", 1)[0]))
        except ValueError:
            continue
    build_number = max(highest + 1, pubspec_build)
    print(f"app_id={app_id}")
    print(f"version_name={version_name}")
    print(f"build_number={build_number}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
