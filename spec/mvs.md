# Minimum Viable Specification (MVS) – CrowFeed

## Goal
Build a portable, battery-powered outdoor prototype that a crow can operate: press a large arcade-style button, watch a 3x3 slot spin on a ~5-inch display, hear audio cues, and receive food on a row or column win. A phone browser or the Flutter phone app shows the live camera with synchronized microphone audio from a Flask server on the Pi. The MVP is the finish line. Stories: [US-M01](stories.md#us-m01)–[US-M24](stories.md#us-m24). A custom PCB is later work. The phone app, one-food play with blanks, training presets, Feed Now, Tray and Button Pay screens, Days calendar, and multi-camera recording are implemented on the 1.2.0 machine. Keyboard and mouse are developer tools, not MVP product requirements.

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
- M-1.10: 3D-printed prototype enclosure with a crow-usable opening. (Confirmed)
- M-1.11: Large arcade-style button the crow can press. (Confirmed)
- M-1.12: Visual display showing idle, spin, win, lose, and out-of-food states. (Confirmed)
- M-1.13: Battery powered and portable. (Confirmed)
- M-1.14: Display is about 5 inches and uses HDMI. (Confirmed)
- M-1.15: On boot, the display plays a start animation before the first roll is allowed. (Confirmed)
- M-1.16: When the final roll is used, or food or the cutoff ends the session early, the display plays an end animation. (Confirmed; early end Assumption)
- M-1.17: After a win is highlighted, the screen darkens and one large centered square per winning line shows the food won. (Confirmed)
- M-1.18: On a loss, the screen darkens and a large red X covers it. (Confirmed)

## R-2 Slot Play
### R-2.1 Round, Grid, Wins, Highlight
- M-2.10: Button press starts a round when the machine is in stock, under cutoff, and has rolls left. (Confirmed)
- M-2.11: Display shows a 3x3 slot; columns spin vertically. (Confirmed)
- M-2.12: Win is 3 matching symbols in a row or column; diagonals never win. (Confirmed)
- M-2.13: `win_rate` is an easily editable variable. Default is 75. (Confirmed)
- M-2.14: Multiple foods can be won in one spin. (Confirmed)
- M-2.15: Each winning line is outlined with a continuous rectangle in its own color. (Confirmed)
- M-2.16: Columns stay stationary while no round is playing. (Confirmed)
- M-2.17: `roll_limit` is an easily editable variable for the number of rolls in a session. Default is 10. (Confirmed; default Assumption)
- M-2.18: The number of rolls left is always shown during play and is counted out before each roll is allowed. The button stays locked during the count. (Confirmed)
- M-2.19: Reels roll smoothly, speed up and slow down gradually, and the whole round is paced slowly enough for a crow to follow. (Confirmed)

## R-3 Food, Stock, and Dispense
### R-3.1 Foods, Stock, Cutoff, Servo
- M-3.10: Four foods: peanuts, blueberries, grapes, mealworms. (Confirmed)
- M-3.11: Each food starts with 10 servings; same food can be awarded 10 times in a row. (Confirmed)
- M-3.12: A food that reaches 0 no longer appears on the reels; a spin never shows a win that needs more servings than are left; spins and dispenses stop when fewer than two foods remain. (Confirmed)
- M-3.13: `total_reward_cutoff` is an easily editable variable; reaching it stops further spins/dispenses even if food remains. A multi-line win that passes it still pays in full. (Confirmed)
- M-3.14: When stopped for empty food or cutoff, a later button press shows a crow-readable out-of-food visual and does not spin or dispense. (Confirmed)
- M-3.15: Servo-controlled opening/dispense; prefer the owned LFD-01M. (Confirmed)

## R-4 Camera and Microphone
### R-4.1 Live View
- M-4.10: Camera live view accessible from a phone over Wi-Fi, served by Flask. MVP uses one Camera Module 3 Wide on the ribbon cable. (Confirmed)
- M-4.11: A microphone captures crow-side sound, and that audio plays synchronized with the live view. (Confirmed)

## R-5 Runtime
### R-5.1 Continuous Power
- M-5.10: Machine stays on continuously while switched on. (Confirmed)

## R-6 Audio Cues
### R-6.1 Speaker, Amplifier, and Crow Cues
- M-6.10: A speaker and amplifier play crow-facing audio cues. (Confirmed)
- M-6.11: A spin sound plays while the columns rotate, as ticks that speed up and slow down with the reels. (Confirmed)
- M-6.12: A sound plays when a column stops rotating. (Confirmed)
- M-6.13: A sound plays for each winning line. (Confirmed)
- M-6.14: A sound plays when rewards are dropped. Several rewards drop one at a time. (Confirmed)
- M-6.15: If the button is pressed during a round, the button stays locked and a unique busy sound plays, distinct from out-of-food and roll sounds. (Confirmed)
- M-6.16: When stopped for empty food or cutoff, a later button press plays a distinct out-of-food sound with the out-of-food visual. (Confirmed)
- M-6.17: Microphone and speaker sit near the outer crow-facing edge of the enclosure. (Confirmed)
- M-6.18: A distinct bad-news sound plays when nothing is won. (Confirmed)
- M-6.19: The start and end animations each have their own sound, in sync with the picture. (Confirmed)
- M-6.20: One sound plays for each roll left during the count. Presses during the count make no sound and are logged. (Confirmed)
- M-6.21: The operator can mute the game sounds. (Confirmed)
