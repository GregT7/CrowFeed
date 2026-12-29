"""The parts of src/machine stay separate: rules, live view, Pi devices and mocks."""

from __future__ import annotations

import ast
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MACHINE = ROOT / "src" / "machine"

RULES = ("slot", "stock", "round", "timeline", "reels", "log")


def _imports(path: Path) -> set[str]:
    """Top-level names of every module the file imports, including inside functions."""
    names = set()
    for node in ast.walk(ast.parse(path.read_text(encoding="utf-8"))):
        if isinstance(node, ast.Import):
            names.update(alias.name.split(".")[0] for alias in node.names)
        elif isinstance(node, ast.ImportFrom):
            names.add((node.module or "").split(".")[0])
    return names


def _run(code: str) -> str:
    """Run code in a fresh Python with src/machine on the path. Returns the error, if any."""
    done = subprocess.run(
        [sys.executable, "-c", f"import sys; sys.path.insert(0, {str(MACHINE)!r}); {code}"],
        capture_output=True,
        text=True,
    )
    return done.stderr.strip()


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    # A None entry in sys.modules makes any import of that module fail.
    rules = ", ".join(f"slot_game.{name}" for name in RULES)
    error = _run(f"sys.modules.update(pygame=None, flask=None); import {rules}")
    check("the slot rules load without pygame or Flask", not error, error)

    error = _run("sys.modules.update(pygame=None, slot_game=None, assets=None); import live_view.server")
    check("the live view loads without pygame or the slot game", not error, error)

    error = _run("import main; assert not any(m.split('.')[0] in ('mocks', 'pi') for m in sys.modules)")
    check("starting up loads neither mocks nor Pi devices until one is picked", not error, error)

    sources = sorted(MACHINE.rglob("*.py"))
    check("source files found", len(sources) > 15, str(len(sources)))
    users = [path.relative_to(MACHINE).as_posix() for path in sources if "mocks" in _imports(path)]
    check("only hardware.py uses the mocks", users == ["hardware.py"], str(users))
    for path in sources:
        for node in ast.walk(ast.parse(path.read_text(encoding="utf-8"))):
            if isinstance(node, ast.ClassDef) and node.name.lower().startswith(("mock", "fake")):
                failures.append(f"mock class {node.name} is in {path.relative_to(ROOT)}")

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
