"""CRFD-52: launcher icons are square and full-bleed."""

from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
IOS = ROOT / "src" / "mobile" / "ios" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
ANDROID = ROOT / "src" / "mobile" / "android" / "app" / "src" / "main" / "res"

IOS_SIZES = {
    "Icon-App-20x20@1x.png": 20,
    "Icon-App-20x20@2x.png": 40,
    "Icon-App-20x20@3x.png": 60,
    "Icon-App-29x29@1x.png": 29,
    "Icon-App-29x29@2x.png": 58,
    "Icon-App-29x29@3x.png": 87,
    "Icon-App-40x40@1x.png": 40,
    "Icon-App-40x40@2x.png": 80,
    "Icon-App-40x40@3x.png": 120,
    "Icon-App-60x60@2x.png": 120,
    "Icon-App-60x60@3x.png": 180,
    "Icon-App-76x76@1x.png": 76,
    "Icon-App-76x76@2x.png": 152,
    "Icon-App-83.5x83.5@2x.png": 167,
    "Icon-App-1024x1024@1x.png": 1024,
}
ANDROID_SIZES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}


def _luma(pixel) -> float:
    red, green, blue = pixel[:3]
    return 0.2126 * red + 0.7152 * green + 0.0722 * blue


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    paths = [(IOS / name, size) for name, size in IOS_SIZES.items()]
    paths += [(ANDROID / folder / "ic_launcher.png", size) for folder, size in ANDROID_SIZES.items()]
    for path, size in paths:
        check(f"{path.name} exists", path.is_file(), str(path))
        if not path.is_file():
            continue
        image = Image.open(path).convert("RGB")
        check(f"{path.name} square", image.size == (size, size), str(image.size))
        corners = [
            image.getpixel((0, 0)),
            image.getpixel((size - 1, 0)),
            image.getpixel((0, size - 1)),
            image.getpixel((size - 1, size - 1)),
        ]
        dark = [pixel for pixel in corners if _luma(pixel) < 18]
        check(f"{path.name} full-bleed corners", not dark, str(corners))

    master = Image.open(IOS / "Icon-App-1024x1024@1x.png").convert("RGB")
    # The old framed icon had near-black corners. Full-bleed art stays brown.
    check("master corners are brown", all(_luma(master.getpixel(xy)) >= 18 for xy in ((0, 0), (1023, 0), (0, 1023), (1023, 1023))))
    center = master.getpixel((512, 480))
    check("master keeps the crow", _luma(center) < 80, str(center))

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
