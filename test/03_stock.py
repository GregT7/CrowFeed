"""TP-12/13/14: starting stock, dispense counts, empty food, cutoff."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

from slot_game.slot import FOODS  # noqa: E402
from slot_game.stock import Stock  # noqa: E402


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    stock = Stock(starting_stock=5, cutoff=10)
    remaining = stock.remaining()
    check("four foods", set(remaining) == set(FOODS), str(remaining))
    check("start 5 each", all(remaining[food] == 5 for food in FOODS), str(remaining))
    check("can start", stock.can_start_round())
    check("not stopped", not stock.is_stopped())
    check("total 0", stock.total_rewards == 0)

    for n in range(1, 6):
        stock.apply_dispense("peanuts")
        check(
            f"peanuts after {n}",
            stock.remaining()["peanuts"] == 5 - n,
            str(stock.remaining()),
        )
        check(f"total after {n}", stock.total_rewards == n)

    check("peanuts empty", stock.remaining()["peanuts"] == 0)
    check("other foods unchanged", stock.remaining()["grapes"] == 5)
    check("one empty food keeps playing", stock.can_start_round())
    check("empty food not available", stock.available() == ("blueberries", "grapes", "mealworms"))

    stock = Stock(starting_stock=1, cutoff=10)
    stock.apply_dispense("peanuts")
    stock.apply_dispense("grapes")
    check("two foods left keeps playing", stock.can_start_round())
    stock.apply_dispense("mealworms")
    check("one food left keeps playing", stock.can_start_round())
    check("one food still available", stock.available() == ("blueberries",), str(stock.available()))
    stock.apply_dispense("blueberries")
    check("no foods left stops", stock.is_stopped())

    stock = Stock(starting_stock=5, cutoff=2)
    stock.apply_dispense("grapes")
    check("cutoff not yet", stock.can_start_round())
    stock.apply_dispense("blueberries")
    check("cutoff reached", stock.total_rewards == 2)
    check("food remains", all(v > 0 for v in stock.remaining().values()), str(stock.remaining()))
    check("cutoff cannot start", not stock.can_start_round())
    check("cutoff stopped", stock.is_stopped())

    later = Stock(starting_stock=5, cutoff=7)
    check("later session cutoff editable", later.cutoff == 7 and later.can_start_round())

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
