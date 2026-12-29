# Project Overview Proposal

## 1. Proposed Project Name
CrowFeed — portable crow-operated 3x3 slot machine

## 2. Elevator Pitch
CrowFeed is a portable, battery-powered outdoor machine that a crow can operate. The crow presses a large arcade-style button, watches a 3x3 slot spin on a ~5-inch display, hears audio cues, and receives food when three matching symbols land in a row or a column. The prototype uses owned Raspberry Pi hardware, a user-designed 3D-printed enclosure, speaker and amplifier, a USB microphone, and a Flask phone live camera view with synchronized audio over Wi-Fi. The MVP is the finish line. The later full design adds a mobile app, multi-camera recording, a custom PCB, and field hardening. Stories: [`stories.md`](stories.md).

## 3. Complexity

### 3.1 Enclosure
- User designs and assembles the prototype enclosure; library 3D-printing service prints the parts
- Crow-usable opening, servo-driven
- Large arcade-style button the crow can press
- Microphone and speaker near the outer crow-facing edge
- Finished prototype keeps wiring enclosed and moving parts free of pinch hazards
- Prototype electronics on modules and a breadboard
- Custom PCB is later work

### 3.2 Slot
- 3x3 grid; each column spins vertically
- Columns stay stationary while idle
- A win is 3 matching symbols in a row or a column; diagonals never win in MVP
- `win_rate` is an easily editable variable, default 75
- `roll_limit` is an easily editable number of rolls per session, default 10
- Rolls left are always shown during play and are counted out before each roll is allowed
- Multiple foods can be won in one spin
- Each winning line is outlined with a continuous rectangle in its own color, then the food won is shown in a large square on a darkened screen
- A loss shows a large red X on a darkened screen
- Display shows start, roll count, idle, spin, win, lose, end, and out-of-food states
- Boot plays a start animation; the end of a session plays an end animation
- Reels speed up and slow down gradually, and rounds are paced slowly enough for a crow to follow
- Display is about 5 inches HDMI

### 3.3 Food
- Four foods: peanuts, blueberries, grapes, mealworms
- Each food starts with 10 servings; the same food can be awarded 10 times in a row
- A food that reaches 0 no longer appears on the reels; spins and dispenses stop when fewer than two foods remain
- `total_reward_cutoff` is an easily editable variable; reaching it stops further spins and dispenses even if food remains; a multi-line win that passes it still pays in full
- When stopped, a later button press shows a crow-readable out-of-food visual and does not spin or dispense
- Servo-controlled opening and dispense; prefer the owned Hiwonder LFD-01M
- Exact one-servo vs multi-servo mechanism is unresolved until the enclosure design

### 3.4 Camera and Microphone
- Owned Camera Module 3 Wide on the owned Raspberry Pi Zero 2 W, ribbon cable
- Live view accessible from a phone over Wi-Fi, served by Flask
- Microphone audio plays synchronized with the live view
- USB mic reaches the OTG hub through the USB extension cable
- Camera Module 3 Wide needs a Pi Zero 22-to-15 pin camera cable; that cable is already owned
- Capture uses libcamera / picamera2
- Camera is rated 0–50°C dry
- Later: multiple cameras through a USB hub; second Pi if load or FPS requires it

### 3.5 Audio
- Speaker and MAX98357A-class amplifier
- Spin ticks that follow the reel speed; sound when a column stops
- Sound for each winning line; sound when rewards drop; bad-news sound when nothing is won
- Start and end sounds in sync with their animations; one sound per roll left during the count
- Operator can mute the game sounds
- Unique busy sound if the button is pressed during a round
- Distinct out-of-food sound with the out-of-food visual
- Later: a gambling-enable mode that turns the roll count on or off

### 3.6 Power
- Portable and rechargeable; the machine stays powered on while switched on
- Use the owned Paopaoyu P5 98Wh bank: 12W USB for the Pi, 18W USB for the servo and button LED, USB-C for display power if it supplies 5V
- Pi Zero 2 W is powered through micro-USB
- Servo runs on a separate 5V rail, not the Pi 5V pin
- Button LED uses that separate 5V rail, not the Pi power pins; grounds are common
- OTG hub plugs into the Pi USB data port; USB mic reaches the hub through the USB extension cable
- ~5-inch display is still a major load; record a watt budget when the model is chosen
- Charge-while-operating through one USB-C cable is ideal, not mandatory
- Later: forward-facing USB-C charge port and operator-only power toggle

## 4. Owned Hardware
- Raspberry Pi Zero 2 W, headerless
- Camera Module 3 Wide
- Pi Zero camera cable, 22-pin to 15-pin
- microSD card, 32GB+
- Hiwonder LFD-01M 14g servo, 4.8–6V, stall up to 1.1A
- Paopaoyu P5 98Wh / 27000mAh power bank
- Hosyond 5-inch 1024x600 HDMI display
- GPIO header, VCE mini-HDMI adapter, MAX98357A amp, speakers, OTG hub, breadboards, jumper wires, soldering station, M3 nuts, 60mm arcade button, USB-A servo pigtails, M3 heat-set inserts, Craftsman drill kit, NewTH USB mic, and USB-A extension cable
- Keyboard and mouse, developer-only

## 5. Compatibility Notes
- Solder a 40-pin GPIO header onto the headerless Pi Zero 2 W (developer setup)
- Camera Module 3 Wide does not include the Zero camera cable; the owned 22-to-15 pin cable covers this
- Pi Zero 2 W has mini-HDMI and one USB OTG port
- Do not power the servo from the Pi 5V pin
- I2S amplifier uses GPIO 18, 19, and 21; the microphone must not collide with those pins
- The MakerSpot OTG hub plugs into the Pi USB data port. The USB microphone plugs into that hub through the USB-A extension cable
- Do not power the button LED from the Pi power pins; grounds are common
- MVP display is about 5 inches; outdoor brightness still matters
- Stick with the owned 98Wh bank; do not buy a replacement power bank for MVP
- Custom PCB, mobile app, and multi-camera recording are later work

## 6. Confirmed vs Assumed

**Confirmed**
- Outdoor, weather-exposed deployment
- Portable, rechargeable, stays on while switched on
- Prefer already-owned hardware
- Prototype with modules and breadboard; custom PCB later
- User designs and assembles a 3D-printed enclosure
- 3x3 slot, vertical columns, row/column wins only in MVP, editable `win_rate` with default 75, multi-food wins, rectangle highlight
- Rolls left shown and counted before each roll; start and end animations with sound; win squares; red X and sound on a loss
- Four foods, 10 servings each; empty foods leave the reels, and the total reward cutoff or fewer than two foods left stops the machine
- Large arcade-style button; servo opening and dispense
- ~5-inch HDMI display
- Speaker, amplifier, and crow audio cues
- Microphone synchronized with phone live view
- Phone live camera view over Wi-Fi, served by Flask; one CSI camera for MVP
- Mobile app, multi-camera recording, PCB, and USB-C front charge port are later

**Assumptions**
- Finished prototype is safe for crow use: no exposed dangerous wiring or pinch hazards
- Slot symbols are the four foods
- Each winning line awards one serving of the matched food
- A multi-food win adds more than 1 to total rewards
- Stock is counted in software from successful dispenses, starting at 10 per food
- `total_reward_cutoff` defaults to 40, the full stock, so the rolls run out before the food does; `roll_limit` defaults to 10 for now, and its final value is unresolved
- When stopped, the idle screen already shows the out-of-food state; a later button press repeats or emphasizes it
- Daytime / fair-weather sessions; camera is rated 0–50°C dry
- Local Wi-Fi or Pi hotspot; no cloud and no custom phone app for MVP
- Runtime hours stay TBD until the 5-inch display and measured load exist
- Owned Paopaoyu P5 USB-C port is shared charge-in and PD-out, so USB-C pass-through is not available
- Exact one-servo vs multi-servo mechanism is unresolved
- Owned mic is the NewTH USB mini microphone, placed at the crow-facing edge with the USB extension cable
- Owned Hosyond 5-inch display nits are unpublished; listing watts are 2.3W
- Owned 60mm button LED is listed at 12V; 5V lighting is unconfirmed
- Keyboard, mouse, OS flashing, and soldering are developer setup

## Minimal Tech Stack
- **Compute:** Raspberry Pi Zero 2 W running Raspberry Pi OS
- **App:** Python service started by systemd on boot
- **Live view server:** Flask, serving the phone browser on local Wi-Fi or a Pi hotspot
- **Camera:** Camera Module 3 Wide with libcamera / picamera2; phone browser live view on local Wi-Fi or a Pi hotspot
- **Microphone:** crow-side mic; audio synced to the live view
- **Audio out:** MAX98357A-class I2S amplifier and 4 ohm 3W speaker
- **Display:** about 5-inch HDMI display
- **Actuation:** Hiwonder LFD-01M on a separate 5V rail; extra servos only if one servo cannot do the job
- **Input:** Large arcade-style button on GPIO
- **Power:** Owned 98Wh bank: 12W USB for the Pi, 18W USB for the servo and button LED, USB-C for the display
- **Logging:** Local event log of rounds, wins, dispenses, remaining stock, total rewards, rolls left, and locked-button presses
- **Prototype build:** Modules, breadboard, 3D-printed enclosure

Keyboard, mouse, OS flashing, soldering, and SD flashing are developer setup for working on the Pi. They are not part of the finished crow machine.

## MVP Finish Line
The MVP is done when a 3D-printed prototype can play its start animation on boot, show and count the rolls left, take a button press, spin a 3x3 slot on a ~5-inch display, play the MVP audio cues, highlight and dispense a row or column win, show a clear loss, enforce stock of 10 per food, `total_reward_cutoff`, and `roll_limit`, play its end animation when the session is over, show the out-of-food visual and sound, and let a phone watch the Flask live camera view with synchronized microphone audio on Wi-Fi.
