# Requirements Specification – CrowFeed

## Goal
Specify the full CrowFeed machine: MVP behavior for the crow-operated 3x3 slot, plus power, camera, audio, software, and later app, multi-camera, recording, and PCB work. The MVP is the finish line. Later items stay in this file so the design can grow without changing MVP scope. Stories live in [`stories.md`](stories.md). MVP stories are US-M01–US-M24. Later stories are US-L01–US-L24.

## Constraints
### C-1 Deployment and Build
- C-1.10: Outdoor weather-exposed deployment. (Confirmed)
- C-1.11: Portable, rechargeable, stays powered on while switched on. (Confirmed)
- C-1.12: Prefer already-owned hardware. (Confirmed)
- C-1.13: Prototype with modules/breadboard; custom PCB later. (Confirmed)
- C-1.14: User designs and assembles a 3D-printed enclosure. Parts are printed through the library 3D-printing service. (Confirmed)
- C-1.15: Safe for crow use: no exposed dangerous wiring or pinch hazards in the finished prototype. (Assumption)

## R-1 Physical Configuration
### R-1.1 Enclosure, Input, Display, Power
- M-1.10: 3D-printed prototype enclosure with a crow-usable opening. (Confirmed) Story: US-M01
- M-1.11: Large arcade-style button the crow can press. (Confirmed) Story: US-M02
- M-1.12: Visual display showing idle, spin, win, lose, and out-of-food states. (Confirmed) Story: US-M03
- M-1.13: Battery powered and portable. (Confirmed) Story: US-M04
- M-1.14: Display is the owned Hosyond 5-inch 1024x600 HDMI panel. Listing watts are 2.3W. Nits stay unpublished. (Confirmed) Story: US-M05
- M-1.15: On boot, the display plays a start animation before the first roll is allowed. (Confirmed) Story: US-M22
- M-1.16: When the final roll is used, or food or the cutoff ends the session early, the display plays an end animation. (Confirmed; early end Assumption) Story: US-M22
- M-1.17: After a win is highlighted, the screen darkens and one large centered square per winning line shows the food won. (Confirmed) Story: US-M23
- M-1.18: On a loss, the screen darkens and a large red X covers it. (Confirmed) Story: US-M23
- R-1.20: Outdoor sessions assume daytime and fair weather. Shade is the first outdoor-readability aid for the display. (Assumption)
- R-1.21: Outdoor brightness still matters on a ~5-inch panel. Typical ~250-nit indoor panels wash out in daylight. Record a watt budget when the 5-inch model is chosen. (Confirmed)

## R-2 Slot Play
### R-2.1 Round, Grid, Wins, Highlight
- M-2.10: Button press starts a round when the machine is in stock, under cutoff, and has rolls left. (Confirmed) Story: US-M06
- M-2.11: Display shows a 3x3 slot; columns spin vertically. (Confirmed) Story: US-M06
- M-2.12: Win is 3 matching symbols in a row or column; diagonals never win in MVP. (Confirmed) Story: US-M07
- M-2.13: `win_rate` is an easily editable variable. Default is 75. (Confirmed) Story: US-M08
- M-2.14: Multiple foods can be won in one spin. (Confirmed) Story: US-M07
- M-2.15: Each winning line is outlined with a continuous rectangle in its own color. (Confirmed) Story: US-M07
- M-2.16: Columns stay stationary while no round is playing. (Confirmed) Story: US-M06
- M-2.17: `roll_limit` is an easily editable variable for the number of rolls in a session. Default is 10. (Confirmed; default Assumption) Story: US-M21
- M-2.18: The number of rolls left is always shown during play and is counted out before each roll is allowed. The button stays locked during the count. (Confirmed) Story: US-M21
- M-2.19: Reels roll smoothly, speed up and slow down gradually, and the whole round is paced slowly enough for a crow to follow. (Confirmed) Story: US-M06
- R-2.20: Slot symbols are the four foods: peanuts, blueberries, grapes, mealworms. (Assumption)
- R-2.21: Each winning line awards one serving of the matched food. (Assumption)
- R-2.22: `win_rate` controls how often a spin produces at least one winning line. (Assumption)

## R-3 Food, Stock, and Dispense
### R-3.1 Foods, Stock, Cutoff, Servo
- M-3.10: Four foods: peanuts, blueberries, grapes, mealworms. (Confirmed) Story: US-M09
- M-3.11: Each food starts with 10 servings; same food can be awarded 10 times in a row. (Confirmed) Story: US-M09
- M-3.12: A food that reaches 0 no longer appears on the reels; a spin never shows a win that needs more servings than are left; spins and dispenses stop when fewer than two foods remain. (Confirmed) Story: US-M10
- M-3.13: `total_reward_cutoff` is an easily editable variable; reaching it stops further spins/dispenses even if food remains. A multi-line win that passes it still pays in full. (Confirmed) Story: US-M10
- M-3.14: When stopped for empty food or cutoff, a later button press shows a crow-readable out-of-food visual and does not spin or dispense. (Confirmed) Story: US-M10
- M-3.15: Servo-controlled opening/dispense; prefer the owned LFD-01M. (Confirmed) Story: US-M11
- R-3.20: Stock is counted in software from successful dispenses, starting at 10 per food. (Assumption)
- R-3.21: Total rewards are counted as dispensed servings. A multi-food win adds more than 1 to total rewards. (Assumption)
- R-3.22: Default `total_reward_cutoff` is 40, the full stock, so the rolls run out before the food does. (Assumption)
- R-3.23: When the machine is stopped for empty food or cutoff, the idle screen already shows the stopped / out-of-food state; a later button press repeats or emphasizes that visual. (Assumption)
- R-3.24: Exact one-servo vs multi-servo mechanism is unresolved. Start from the owned LFD-01M and add actuators only if one servo cannot open and dispense four foods. (Assumption)
- R-3.25: LFD-01M is a 14g servo, 4.8–6V, stall current up to 1.1A. Drive it from a separate 5V rail with common ground. (Confirmed)

## R-4 Camera and Microphone
### R-4.1 Live View
- M-4.10: Camera live view accessible from a phone over Wi-Fi, served by Flask. MVP uses one Camera Module 3 Wide on the ribbon cable. (Confirmed) Story: US-M12
- M-4.11: A microphone captures crow-side sound, and that audio plays synchronized with the live view. MVP mic is the owned NewTH USB mini microphone. (Confirmed) Story: US-M13

## R-5 Runtime
### R-5.1 Continuous Power
- M-5.10: Machine stays on continuously while switched on. (Confirmed) Story: US-M04
- R-5.20: Runtime hours stay TBD until the 5-inch display is chosen and the load is measured. (Assumption)

## R-6 Power
- R-6.10: Pi Zero 2 W is powered via micro-USB. (Confirmed)
- R-6.11: Servo runs on a separate 5V rail, not the Pi 5V pin. (Confirmed)
- R-6.18: Button LED uses a separate 5V rail from the same bank, not the Pi 5V or 3.3V pins. Button switch uses GPIO. LED ground, switch ground, servo ground, and Pi ground are common. (Confirmed)
- R-6.12: Display is the dominant load. (Confirmed)
- R-6.13: MVP display is the owned Hosyond 5-inch panel; listing reports 2.3W. (Confirmed)
- R-6.14: Charge-while-operating via one USB-C is ideal, not mandatory. (Confirmed)
- R-6.15: Use the owned Paopaoyu P5 98Wh bank. Listing ports: 100W AC, 65W PD USB-C in/out, 12W USB, 18W USB. USB-C is shared charge/output, so pass-through on that one USB-C port is not available. (Confirmed)
- R-6.16: Rough always-on load is Pi + camera + Wi-Fi + audio about 4–7W, plus the owned 5-inch display at 2.3W. Field load excludes keyboard and mouse. (Assumption)
- R-6.17: Stick with the owned 98Wh bank. Do not buy a replacement power bank for MVP. (Confirmed)

## R-7 Camera
- R-7.10: Camera Module 3 Wide needs a Pi Zero 22-to-15 pin cable. The module does not include that cable. (Confirmed)
- R-7.11: Camera capture and live view use libcamera / picamera2. (Confirmed)
- R-7.12: Camera is rated 0–50°C dry. (Assumption)
- R-7.13: Phone live view uses local Wi-Fi or a Pi hotspot. Flask serves that browser view. No cloud and no custom phone app for MVP. (Confirmed)
- R-7.14: MVP uses one CSI camera. Later multi-camera uses a USB hub; a second Pi is allowed if Zero 2 W load or FPS suffers. (Confirmed)

## R-8 Software
- R-8.10: Python service runs the slot, display, stock, dispense, camera view, microphone, and audio cues. (Confirmed)
- R-8.18: Flask serves the MVP phone-browser live view and synchronized microphone audio. (Confirmed)
- R-8.11: systemd starts the service on boot. (Confirmed)
- R-8.12: Local event log records timestamp, grid result, winning lines, foods dispensed, remaining stock, total rewards, rolls left, and button presses ignored during a round or stop. (Confirmed)
- R-8.13: Phone browser shows the live camera view with synchronized microphone audio. (Confirmed)
- R-8.14: During a round the button is locked. Extra presses do not start another round; they play the busy sound and are logged. Presses during the roll count are only logged. (Confirmed)
- R-8.15: Config holds `win_rate`, `total_reward_cutoff`, and `roll_limit` as easily editable variables. (Confirmed)
- R-8.16: Display assets cover the four foods, win outline, lose, and out-of-food states. (Confirmed)
- R-8.17: Audio assets cover spin, column stop, winning line, lose, reward drop, busy, out-of-food, start, roll count, and end. (Confirmed)

## R-9 Audio
- M-6.10: A speaker and amplifier play crow-facing audio cues. (Confirmed) Story: US-M14
- M-6.11: A spin sound plays while the columns rotate, as ticks that speed up and slow down with the reels. (Confirmed) Story: US-M15
- M-6.12: A sound plays when a column stops rotating. (Confirmed) Story: US-M15
- M-6.13: A sound plays for each winning line. (Confirmed) Story: US-M16
- M-6.14: A sound plays when rewards are dropped. Several rewards drop one at a time. (Confirmed) Story: US-M16
- M-6.15: If the button is pressed during a round, the button stays locked and a unique busy sound plays, distinct from out-of-food and roll sounds. (Confirmed) Story: US-M17
- M-6.16: When stopped for empty food or cutoff, a later button press plays a distinct out-of-food sound with the out-of-food visual. (Confirmed) Story: US-M18
- M-6.17: Microphone and speaker sit near the outer crow-facing edge of the enclosure. (Confirmed) Story: US-M19
- M-6.18: A distinct bad-news sound plays when nothing is won. (Confirmed) Story: US-M23
- M-6.19: The start and end animations each have their own sound, in sync with the picture. (Confirmed) Story: US-M22
- M-6.20: One sound plays for each roll left during the count. Presses during the count make no sound and are logged. (Confirmed) Story: US-M21
- M-6.21: The operator can mute the game sounds. (Confirmed) Story: US-M24
- R-9.10: MVP audio uses a MAX98357A-class I2S amplifier and a 4 ohm 3W speaker. I2S amp pins are GPIO 18, 19, and 21. (Confirmed)
- R-9.11: The microphone path must not collide with the I2S amp pins. MVP mic is USB. The MakerSpot OTG hub plugs into the Pi USB data port, and the USB-A extension cable carries the mic to the crow-facing edge. (Confirmed)
- R-9.12: Custom PCB is later work and out of MVP. Prototype electronics stay on modules and a breadboard. (Confirmed)

## R-10 Later Full Design
These items are not MVP. They belong to the full design and [`stories.md`](stories.md).

- R-10.10: Mobile app provides live view, record start/stop, file management, settings, health test, logs, SSH/terminal, and export to phone photos. (Confirmed, later) Stories: US-L01–US-L12
- R-10.11: Multiple cameras; the app can select the main view. Recording captures all views. (Confirmed, later) Story: US-L02, US-L03
- R-10.12: A recording produces a folder containing each camera view, microphone, speaker output, screen recording, and logs. Folders and files can be renamed. Sort by creation time or last update, ascending or descending. Video and screen recordings show a screenshot preview; audio and logs use generic icons. The folder icon uses a still from the main recording. (Confirmed, later) Stories: US-L04–US-L07
- R-10.13: Speaker-output audio is stored so it can be synced with the video. (Confirmed, later) Story: US-L05
- R-10.14: App settings include `win_rate`, food selection, winning rules for vertical, horizontal, and optional diagonal, and `total_reward_cutoff`. (Confirmed, later) Story: US-L08
- R-10.15: Settings can auto-generate a combined file and choose which sources to combine. (Confirmed, later) Story: US-L09
- R-10.16: The Pi hosts a passworded Wi-Fi network. Only the operator can SSH. The app can store a new SSH private key. (Confirmed, later) Story: US-L10
- R-10.17: The Pi stores session data in SQLite. (Confirmed, later) Story: US-L11
- R-10.18: The app shows live logs with filtering, including Pi temperature, free memory, and events. A startup health test shows green check / red X per part and those icons filter the logs. Setup also shows visual and log output so each part can be checked. (Confirmed, later) Stories: US-L12, US-L13
- R-10.19: Custom PCB and a forward-facing USB-C charge port. (Confirmed, later) Story: US-L14
- R-10.20: Operator can connect over Wi-Fi and show/control the Pi desktop on the machine display with VNC, or with keyboard and mouse. (Confirmed, later) Story: US-L15
- R-10.21: After carry, rotation, or shake, food stays in storage, parts do not lodge, and dispense still works. The machine is stable on small inclines, portable, and cleanable without damaging internals. (Confirmed, later) Stories: US-L16, US-L17
- R-10.22: Food storage and dispense parts are easy for a human to open, sanitize, restock, and debug. Crows cannot pry parts off to reach stored food. Dispensed food is easy for a crow to take. The machine is safe for crows and the operator. (Confirmed, later) Stories: US-L18, US-L19
- R-10.23: The machine works in Texas heat. Only the operator can toggle power; crows cannot turn it off. On/off state is easy for the operator to see so battery can be conserved. (Confirmed, later) Stories: US-L20, US-L21
- R-10.24: Counting the remaining rolls is now MVP (M-2.18, M-6.20). Still later: turning the count on or off as a gambling-enable mode, and counting completed rolls. (Confirmed, later) Story: US-L22
- R-10.25: Dispense is highly reliable. The crow-facing button is easy and reliable for a crow to press. (Confirmed, later) Stories: US-L23, US-L24

## Compatibility Notes
- Solder a 40-pin GPIO header onto the headerless Pi Zero 2 W.
- Camera Module 3 Wide does not include the Zero camera cable. The 22-pin to 15-pin Zero cable is already owned.
- Pi Zero 2 W has mini-HDMI and one USB OTG port.
- Do not power the servo from the Pi 5V pin.
- I2S amplifier uses GPIO 18, 19, and 21. The microphone must not reuse those pins.
- The MakerSpot OTG hub plugs into the Pi USB data port. The USB microphone plugs into that hub through the USB-A extension cable.
- Do not power the button LED from the Pi 5V or 3.3V pins. Button LED uses the separate 5V rail; button switch uses GPIO; grounds are common.
- MVP display is about 5 inches HDMI. Outdoor brightness still matters.
- Place microphone and speaker near the outer crow-facing edge.
- Camera 0–50°C dry vs Texas heat is a later field risk; shade and enclosure heat stay design notes.
- Stick with the owned 98Wh bank. Do not buy a replacement power bank for MVP.

## Owned Hardware
- Raspberry Pi Zero 2 W, headerless
- Camera Module 3 Wide
- Pi Zero camera cable, 22-pin to 15-pin
- microSD card, 32GB+
- Hiwonder LFD-01M 14g servo, 4.8–6V, stall up to 1.1A
- Paopaoyu P5 98Wh / 27000mAh power bank, with 12W USB, 18W USB, 65W PD USB-C, and AC outlet
- Keyboard and mouse, developer-only
- Hosyond 5-inch 1024x600 HDMI display
- GPIO header, VCE mini-HDMI adapter, MAX98357A amp, CQRobot speakers, OTG hub, breadboards, jumper wires, YIHUA soldering station, M3 nuts, 60mm arcade button, USB-A servo pigtails, M3 heat-set inserts, Craftsman drill kit, NewTH USB mic, and USB-A extension cable

## Build Notes (Developer Setup)
Keyboard and mouse, OS flashing, soldering the GPIO header, and SD flashing are developer setup for working on the Pi. They are not product requirements of the finished crow machine. The bought OTG hub is part of the finished MVP USB path for the microphone. Soldering gear and a power drill are acceptable buys.
