# Crow training ladder

Advance only after the crows look comfortable on the current step. If they stop coming, go back one step.

The machine hardware stays the same. A training mode is only a preset. Picking one fills the mapped settings. Every mapped setting stays editable afterward. The machine follows the saved settings.

1. **Tray** — The machine stays quiet. Put peanuts on the open tray, the food they already take. Use Feed Now to drop peanuts and let the crows get used to the servo.
2. **Button Pay** — A press drops peanuts at once. Win rate 100. No spin. This is the key lesson: press, then food.
3. **Short Slot** — Still 100% wins and a short spin. Peanuts can be the only food on the reels. Blanks keep a later non-100% win rate possible.
4. **Full** — Current slot timings and sounds, with whatever foods you select. `win_rate` stays the real payout chance even if only peanuts are selected.

**Feed Now** on Live: pick peanuts, blueberries, grapes, or mealworms, then drop that food. The picker defaults to peanuts. You decide when to drop.

Stay on Tray until the crows eat peanuts from the tray and wait through a Feed Now drop. Stay on Button Pay until they press on their own. Then Short Slot, then Full. Add the other foods after they already use the machine.

The Game Display follows `button_action`, not the preset name. Tray shows a dark screen and one large still `pay_food` picture, with no reels, roll count, win, or lose, and button presses stay ignored. Button Pay shows the same large still food while idle; after a press the food scales up, drops, then returns to the idle food, with no spin, red X, or reels. Short Slot and Full keep the slot screens.
