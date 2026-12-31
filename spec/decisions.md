# Decisions

Times are America/Chicago.

## 2026-12-27 11:32 — Outdoor weather-exposed MVP

The MVP is an outdoor, weather-exposed machine. Daytime / fair-weather sessions are the working assumption until shade vs full sun is decided.

## 2026-12-27 11:32 — Display size left open

~~Display size is left open. Spec a power budget and pick the panel later. Outdoor brightness matters; do not lock a 15.6 in 250-nit panel as the choice.~~ Superseded 2026-12-27 13:50: MVP display is about 5 inches.

## 2026-12-27 12:09 — Arcade button is acceptable

A large arcade-style button is acceptable for MVP. An IP65 / weatherproof button is not required.

## 2026-12-27 12:09 — User will design and assemble a 3D-printed enclosure

I will design and assemble the enclosure myself: 3D print plus drills, screws, and similar hardware. MVP includes at least a 3D-printed prototype enclosure.

## 2026-12-28 19:14 — Library 3D printing, no filament spool

Use the library 3D-printing service for enclosure parts. Do not buy a PLA filament spool. Pay the library at print time for the parts created.

## 2026-12-27 12:09 — Breadboard electronics acceptable for MVP

Breadboard wiring is acceptable for MVP. Prototype with modules first.

## 2026-12-27 12:09 — Audio and custom PCB out of MVP

~~Audio, amplifier, speaker, and a custom PCB are out of MVP.~~ Superseded 2026-12-27 13:50: audio cues, amplifier, and speaker are now MVP. Custom PCB stays later.

## 2026-12-27 12:09 — Foods

Foods are peanuts, blueberries, grapes, and mealworms.

## 2026-12-27 12:09 — Slot rules

The game is a 3x3 slot. Columns spin vertically. Wins are row or column only; diagonals do not count. `win_rate` is editable. Multiple foods can be won in one spin. Winning cells are outlined with a continuous rectangle.

## 2026-12-27 12:09 — Stock and out-of-food stop

~~Each food is stocked for 5 servings.~~ Superseded 2026-12-28 21:44: 10 servings. ~~If any food is empty, the machine stops running rounds.~~ Superseded 2026-12-28 21:17: an empty food leaves the reels and play continues. A later button press while stopped shows a crow-readable out-of-food visual.

## 2026-12-28 21:17 — Empty foods leave the reels; multi-line wins pay in full

A food with no servings left no longer appears on the reels, and the machine keeps playing with the foods that remain. A multi-line win pays every line, even if that passes `total_reward_cutoff`; the machine stops after that round. Assumed: a spin never shows a win that needs more servings of a food than are left, and the machine stops when fewer than two foods remain, because one food alone would win on every line.

## 2026-12-28 21:22 — Rolls left, start and end animations

The display shows the number of rolls left, and the machine communicates it before every roll is allowed. The machine plays a start animation and sound on boot, and an end animation and sound when the final roll is used. Assumed: a session has an editable `roll_limit`, default 10; rolls left are counted out as coins with one sound each while the button is locked; the ending also plays when `total_reward_cutoff` or stock stops the machine early.

## 2026-12-28 21:39 — Default win rate 75, and prototype feedback joins the MVP

Default `win_rate` is 75. The behavior settled while trying the mock machine is now part of the MVP:

- Reels roll like a drum, speed up and slow down gradually, and tick in time with their speed.
- A win outlines each line in its own color, then shows one large square per winning line for 10 seconds.
- A loss shows a large red X on a darkened screen with a bad-news sound.
- Rounds are slow so a crow can follow them. Win and lose sounds stay short, and are the loudest cues.
- The operator can mute the game sounds.
- Counting the remaining rolls moves from later work (US-L22) to MVP (US-M21).

## 2026-12-28 21:44 — Enough food that the rolls always run out first

Each food is stocked for 10 servings and `total_reward_cutoff` is 40, the full stock, so a session ends because the rolls are used up. Simulated at `win_rate` 75 and `roll_limit` 10: none of 20,000 sessions ended early, and a session gives out about 10 servings. The cutoff and the fewer-than-two-foods stop stay as safety limits. Raising `roll_limit` or `win_rate` needs more stock.

## 2026-12-27 12:09 — Prefer owned LFD-01M

~~Prefer the owned Hiwonder LFD-01M. Extra servos are allowed if one servo cannot do the 4-food + door job.~~ Superseded 2026-12-29: four LFD-01M-class servos, one per food.

## 2026-12-27 12:09 — Phone live camera view

Phone live camera view is over local Wi-Fi, served by Flask. No cloud and no custom phone app for MVP.

## 2026-12-27 12:18 — Editable total reward cutoff

`total_reward_cutoff` is editable. Reaching it stops the machine. Assumed: each dispensed serving increments the total, so a multi-food win can add more than 1.

## 2026-12-27 12:20 — Tests cover the working crow machine

Tests cover the working crow machine, not developer setup. Keyboard/mouse, OS flashing, soldering, and similar bring-up chores stay out of the test plan.

## 2026-12-27 12:20 — Keyboard and mouse are developer-only

Keyboard and mouse are developer-only. They are not part of the finished machine.

## 2026-12-27 12:20 — Living design vs MVP finish line

`design.md` is the living overall design. The MVP finish line lives in `pop.md` / `mvs.md`.

## 2026-12-27 12:21 — The MVP is the finish line

The MVP is the finish line for this spec pack. Later items such as the mobile app and PCB stay out of that finish line. Audio is now part of MVP as of 2026-12-27 13:50.

## 2026-12-27 11:32 — Prefer owned 98Wh bank first

Use the owned 98Wh power bank. Stick with this bank for MVP.

## 2026-12-27 17:55 — Stick with the owned 98Wh bank

MVP power stays on the owned 98Wh bank. Do not buy a replacement power bank.

## 2026-12-27 17:55 — Additional owned hardware

Already owned, do not rebuy: keyboard, mouse, Pi Zero camera cable 22-pin to 15-pin, and microSD card 32GB+.

## 2026-12-27 18:09 — Chosen HDMI adapter, soldering station, and owned USB-to-micro cable

Buy the VCE mini-HDMI to HDMI adapter for the Pi Zero display path. Buy the YIHUA 926 III soldering station. USB-to-micro cable is already owned. Do not buy a USB-C to micro-USB cable pack.

## 2026-12-28 18:16 — Chosen buttons, owned M3 self-tapping screws, skip charger

~~Buy the uxcell 60mm arcade button 5-pack.~~ Superseded 2026-12-28 18:18: drop that listing because the LED must work. M3 self-tapping screws are already owned. Still buy M3 nuts and heat-set inserts. Do not buy a USB-C PD charger. The YIHUA 926 III kit does not include PLA filament. Use a USB microphone whose listing includes Raspberry Pi Zero 2 W.

## 2026-12-28 18:18 — Owned Paopaoyu P5 bank powers Pi and servo

The owned 98Wh bank is the Paopaoyu P5, 27000mAh. Use its 12W USB port for the Pi and its 18W USB port as the separate servo 5V rail. Do not buy a separate servo supply. USB-C is charge-in and PD-out on the same port.

## 2026-12-28 18:18 — Button LED must work

The crow button LED must light from the machine supply. Do not lock a 12V-only LED button as the MVP buy.

## 2026-12-28 18:38 — Chosen servo USB-A pigtail

Buy the minidodoca USB Type-A 2-pin pigtail 6-pack, B0DKH99X1D, $9.99. The bank USB ports that take this plug are USB-A shaped. Use one pigtail from the 18W USB-A port to servo 5V and GND.

## 2026-12-28 19:10 — Bought MVP parts

Bought and now owned: GPIO header B0756KM7CY, VCE mini-HDMI adapter B0FH2D6SDJ, Hosyond 5-inch 1024x600 display B0FJY638N3, MAX98357A 2-pack B0DPJRLMDJ, CQRobot speakers B0822Z4LPH, MakerSpot OTG hub B01JL837X8, M3 nuts B082D6M295, ELEGOO 4-piece breadboard kit B0CXF1B6GB, YIHUA 926 III B082F1RKTM, and ASHATA 60mm red LED button B097DXZMFL. The breadboard kit does not include jumper wires. The button listing says the LED working voltage is 12V.

## 2026-12-28 19:13 — Bought drill, heat-set inserts, and servo pigtails

Bought and now owned: CRAFTSMAN V20 drill kit B07KKGXFF5, Kadrick M3 heat-set insert kit B0FD88XTV4 with insert tip, and minidodoca USB-A 2-pin pigtail 6-pack B0DKH99X1D. The drill kit does not include drill bits.

## 2026-12-28 19:24 — Bought mic and USB extension; jumper wires already owned

Bought and now owned: NewTH USB mini microphone B0HMCK7FTX and 1.6 ft USB-A male-to-female extension cable B0DYH5V2F8. Jumper wires are already owned. Use the extension so the mic can sit at the crow-facing edge while the hub stays with the Pi.

## 2026-12-28 19:31 — Budget separates on-hand hardware from CrowFeed purchases

Already-on-hand hardware such as the Pi and power bank stays separate from parts bought for CrowFeed. The CrowFeed Amazon purchase listing total is $248.20 before tax, about $250 paid. The bought button is [ASHATA 60mm red LED button](https://www.amazon.com/753-Arcade-Buttons-Button-Switch/dp/B097DXZMFL).

## 2026-12-27 11:32 — Charge-while-operating is ideal, not mandatory

Charge-while-operating via one USB-C is ideal, not mandatory. The Pi itself is still powered through micro-USB; the bank still needs internal 5V distribution.

## 2026-12-27 13:50 — MVP now includes audio, mic, and a ~5-inch display

MVP now includes speaker and amplifier audio cues, a microphone whose audio plays synchronized with the live view, and a display of about 5 inches. Phone browser live view stays MVP. No custom app yet.

## 2026-12-27 13:50 — App, multi-camera, recording, PCB, and USB-C front port are later

Mobile app, multi-camera, recording manager, custom PCB, and a forward-facing USB-C charge port are full design, not MVP. Field hardening, roll-count audio, and gambling-enable mode are also later.

## 2026-12-27 13:50 — MVP camera stays one CSI Camera Module 3 Wide

MVP camera stays one Camera Module 3 Wide on the ribbon cable. Later multi-cam uses a USB hub. A second Pi is allowed if Zero 2 W load or FPS requires it.

## 2026-12-27 13:50 — stories.md and sprint.md join the spec pack

`stories.md` and `sprint.md` join the spec pack. `mvs.md` and `req.md` reference stories.

## 2026-12-28 19:43 — Button LED separate rail, Flask MVP, wiring diagram

The arcade button LED uses a separate 5V rail from the same bank, not the Pi Zero 2 W power pins. The button switch uses GPIO. Grounds are common. Flask is the MVP phone live-view server. The OTG hub plugs into the Pi USB data port, and the USB mic reaches that hub through the USB-A extension cable.

## 2026-12-28 22:05 — Code layout

All code is in `src/`, split by system. `src/machine/` is the Python program, with the slot game, the live view and the Pi devices in separate folders. Mock devices live in `test/mocks/`, outside `src/`; only `hardware.py` loads them, and only in mock mode. The slot game and the live view do not import each other.

## 2026-12-28 22:10 — Phone app in Flutter

The phone app is a Flutter app in `src/mobile/`, for iPhone and Android, with the ID `com.gregt7.crowfeed`. It has real screens for live view, recordings, settings, logs, days, and health. iPhone builds run on a macOS cloud agent, because development is on Windows.

## 2026-12-29 01:05 — Four hopper-gate servos and serving sizes

Four foods, four hoppers, four LFD-01M-class servos. One servo per food. One serving is 2 blueberries, 2 mealworms, 1 grape, or 1 peanut.

Each hopper has a metering pocket. At rest the pocket sits under the hopper and fills. The servo moves the pocket away, a shutter covers the hopper so bulk food stays in storage, the pocket dumps to the crow tray, then the pocket returns and refills. Do not open the hopper straight to the crow. A timed gate is not the meter. The crow tray stays open. There is no fifth door servo.

`dispense(food)` moves only that food's servo through fill, dump, and return. Move only one servo at a time: the 18W USB rail is 3.6A at 5V, and one LFD-01M stall is up to 1.1A. Servo power stays on the separate 5V rail with common ground, never Pi 5V.

GPIO: keep button 17 and I2S 18/19/21. Default servo pins in the `servo_gpio` setting: peanuts 12, blueberries 13, grapes 16, mealworms 20. Three extra LFD-01M-class servos are required, about $8–15 each. Do not invent Amazon orders for them.

## 2026-12-29 17:44 — Drop gambling-enable mode

Remove the later gambling-enable mode (US-L22, R-10.24) that would turn the roll count on or off or count completed rolls. The MVP count of remaining rolls stays.

## 2026-12-30 — Training machine and phone app 1.2.0

The machine follows `button_action`, not the preset name. Tray and Button Pay show one large still food. One selected food plays with blanks. Feed Now drops a chosen food and locks while the drop runs. The phone app is real: Live streams in real time, Days keeps a calendar with day notes, Health keeps part logs on Health, and a finished recording folder can be deleted.

## Unresolved questions

- Hosyond 5-inch display nits; listing watts are 2.3W
- Library 3D-print cost, once parts exist
- Whether the owned 12V-listed button LED lights on the 5V machine supply
- Runtime hours
- Budget cap
- Wi-Fi join vs Pi hotspot
- Shade vs full sun
- Final `roll_limit`; it is 10 for now
- Whether idle screen already shows stopped state before the button press
