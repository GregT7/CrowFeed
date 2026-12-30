# Design Specification – CrowFeed
**Description:** Living overall design of the full intended machine as it evolves. This file has two labeled parts: the MVP design, and the later full design. It is not an MVP-only snapshot.

**Confirmed MVP:** outdoor portable machine; 3x3 vertical reels; idle columns stay still; row/column wins only; editable `win_rate` (default 75), `total_reward_cutoff`, and `roll_limit`; rolls left shown and counted before each roll; start and end animations; multi-food wins; rectangle highlight, then win squares; red X on a loss; peanuts, blueberries, grapes, mealworms; 10 servings each; empty foods leave the reels; the roll limit, the cutoff, or fewer than two foods stops the machine; out-of-food visual and sound; four hopper-gate servo dispensers with metering pockets; ~5-inch HDMI display; speaker and amplifier cues; microphone synced to phone live camera on Wi-Fi; one CSI Camera Module 3 Wide; 3D-printed enclosure; arcade button; battery power; Flask live-view server.

**Later:** custom PCB, forward USB-C charge port, VNC/desktop control, field hardening. The Flutter phone app, training presets, one-food play with blanks, Feed Now, and recording folders are in the 1.2.0 software.

**Assumptions:** daytime / fair-weather sessions; camera 0–50°C dry; local Wi-Fi or Pi hotspot; slot symbols are the four foods; one winning line awards one serving; stock counted from successful dispenses; `total_reward_cutoff` 40, the full stock; final `roll_limit` unresolved, 10 for now; owned Hosyond 5-inch display nits unpublished.

GitHub’s Mermaid preview uses text labels so the diagrams still preview on GitHub.

## MVP vs Later
- **MVP:** crow-operated slot with audio, mic, ~5-inch display, one ribbon camera, Flask phone-browser live view.
- **Phone app and training machine:** Flutter app, Tray and Button Pay screens, Feed Now, Days, and recording folders.
- **Later:** remaining hardware hardening in [Later Design](#later-design). Stories: [`stories.md`](stories.md). Tickets: [`sprint.md`](sprint.md).

## MVP Hardware Architecture Diagram
_Description:_ Camera, button, USB mic, speaker, 5-inch display, and four hopper-gate servos sit around the Pi Zero 2 W. The MakerSpot OTG hub plugs into the Pi USB data port. The USB mic reaches that hub through the USB-A extension cable. The phone reaches the Flask server over Wi-Fi.

```mermaid
flowchart LR
  subgraph crow["Crow side"]
    direction TB
    Btn[Arcade button]
    Open[Crow-usable opening]
    Disp[5in HDMI display]
    Mic[USB microphone]
    Spk[Speaker]
  end
  subgraph compute["Compute"]
    direction TB
    Pi[Pi Zero 2 W]
    Hub[OTG USB hub]
    Cam[Camera Module 3 Wide]
    Amp[MAX98357A]
    Cam ---|22-to-15 pin cable| Pi
    Amp --- Pi
    Hub ---|Pi USB data| Pi
  end
  subgraph act["Dispense"]
    direction TB
    Servos[Four LFD-01M-class servos]
    Hoppers[Four food hoppers with metering pockets]
    Servos --- Hoppers
  end
  subgraph net["Watch"]
    direction TB
    Phone[Phone browser on Wi-Fi]
  end
  Btn ---|GPIO switch| Pi
  Mic ---|USB-A extension| Hub
  Amp --- Spk
  Pi ---|mini-HDMI| Disp
  Pi ---|PWM 12 13 16 20| Servos
  Pi --- Phone
```

The OTG hub is the USB expander for the Pi Zero 2 W. The Pi has one USB data port, and that port is micro-USB. The hub plugs into that data port, not the PWR IN port. The NewTH microphone is a USB-A stick, so it does not plug into GPIO. It plugs into the hub through the USB-A extension cable, which lets the mic sit at the crow-facing edge while the Pi and hub stay inside.

## MVP Wiring Diagram
_Description:_ Breadboard prototype wiring for power, ground, GPIO, USB, HDMI, and audio. All grounds meet on one common ground. The button switch uses GPIO. The button LED uses a separate 5V rail from the same bank, not the Pi 5V pins.

```mermaid
flowchart TB
  Bank[Paopaoyu P5 bank]
  Usb12[12W USB]
  Usb18[18W USB]
  UsbC[USB-C]
  PiPwr[Pi PWR IN micro-USB]
  Pi[Pi Zero 2 W]
  PiUsb[Pi USB data micro-USB]
  Hub[OTG hub]
  Ext[USB-A extension]
  Mic[USB mic]
  DispPwr[Display USB-C]
  Disp[5in HDMI display]
  Hdmi[VCE mini-HDMI adapter plus HDMI cable]
  ServoPigtail[USB-A pigtail]
  Servos[Four LFD-01M-class servos]
  LedRail[Button LED 5V]
  BB[Breadboard]
  BtnSw[Button switch]
  BtnLed[Button LED]
  Amp[MAX98357A]
  Spk[Speaker]
  Cam[Camera Module 3 Wide]

  Bank --> Usb12 --> PiPwr --> Pi
  Bank --> Usb18 --> ServoPigtail
  ServoPigtail -->|5V| Servos
  ServoPigtail -->|5V tap| LedRail --> BtnLed
  Bank --> UsbC --> DispPwr --> Disp
  Pi -->|mini-HDMI| Hdmi --> Disp
  Pi --> PiUsb --> Hub --> Ext --> Mic
  Pi -->|CSI| Cam
  Pi -->|GPIO header| BB
  BB -->|GPIO switch| BtnSw
  BB -->|GPIO 18 19 21| Amp --> Spk
  BB -->|PWM 12 13 16 20| Servos
  PiPwr -.->|GND| BB
  ServoPigtail -.->|GND| BB
  BtnSw -.->|GND| BB
  BtnLed -.->|GND| BB
  Servos -.->|GND| BB
  Amp -.->|GND| BB
```

### Connection table

| From | To | Wire / cable | Notes |
| --- | --- | --- | --- |
| Bank 12W USB | Pi PWR IN | USB-A to micro-USB | Pi power only |
| Bank 18W USB | USB-A pigtail | USB-A plug | Separate 5V rail |
| Pigtail red | Four servo 5V leads and button LED+ | 5V | Same bank rail, not Pi 5V pins |
| Pigtail black | Common ground | GND | Tie to Pi GND, each servo GND, LED-, amp GND, breadboard GND |
| Bank USB-C | Display USB-C | Display USB-C cable | Confirm this port gives the display 5V |
| Pi mini-HDMI | Display HDMI | VCE adapter + HDMI cable | Video only |
| Pi USB data | OTG hub | Hub micro-USB plug | Data port, not PWR IN |
| OTG hub USB-A | USB extension male | USB-A | Hub stays with the Pi |
| USB extension female | USB mic | USB-A | Mic sits at crow-facing edge |
| Pi CSI | Camera Module 3 Wide | 22-to-15 pin cable | Ribbon camera |
| Button switch | Breadboard to GPIO | Jumper wires | Dry contact; no LED power on this pair |
| Button LED+ | Servo-rail 5V | Jumper / pigtail tap | LED has polarity |
| Button LED- | Common ground | Jumper | Same ground as Pi |
| Pi GPIO 18, 19, 21 | MAX98357A | Breadboard / jumpers | I2S audio |
| Amp | Speaker | Speaker leads | One 4 ohm 3W speaker for MVP |
| Pi GPIO 12 | Peanuts servo signal | Breadboard / jumper | Signal only |
| Pi GPIO 13 | Blueberries servo signal | Breadboard / jumper | Signal only |
| Pi GPIO 16 | Grapes servo signal | Breadboard / jumper | Signal only |
| Pi GPIO 20 | Mealworms servo signal | Breadboard / jumper | Signal only |
| Pi GND | Breadboard GND rail | Jumper | Common ground hub |

Ground rules:
- Ground is the shared return path. Every powered part needs its ground tied to the same common ground.
- Button switch ground, button LED ground, each servo ground, amp ground, and Pi ground all meet.
- Do not power the button LED from the Pi 5V or 3.3V pins.
- The button switch itself does not need a power supply. It only closes a GPIO-to-ground contact.
- The bought button LED is listed at 12V. Power it from the separate 5V rail and test whether it lights. Do not use the bank AC outlet for MVP.

## Power Architecture Diagram
_Description:_ The owned 98Wh bank is the power source. 12W USB feeds the Pi. 18W USB feeds the four-servo rail and the button LED. USB-C feeds the display. The OTG hub and USB mic take USB power from the Pi USB data port.

```mermaid
flowchart LR
  Bank[Owned 98Wh bank]
  Bank --> Usb12[12W USB]
  Bank --> Usb18[18W USB]
  Bank --> UsbC[USB-C]
  Usb12 --> PiPwr[Pi micro-USB PWR IN]
  Usb18 --> ServoPwr[Servo 5V rail]
  ServoPwr --> LedPwr[Button LED 5V]
  UsbC --> DispPwr[Display power]
  PiPwr --> Pi[Pi Zero 2 W]
  DispPwr --> Disp[5in HDMI display]
  ServoPwr --> Servos[Four LFD-01M-class servos]
  Pi -->|USB data 5V| Hub[OTG hub]
  Hub --> Mic[USB mic]
  Pi -->|5V| Amp[MAX98357A]
  Pi ---|PWM| Servos
  Pi ---|GPIO| Btn[Button switch]
```

Power rules:
- Pi Zero 2 W is powered through micro-USB PWR IN.
- The four servos run on a separate 5V rail with common ground. Do not power any servo from the Pi 5V pin. LFD-01M stall current is up to 1.1A. The 18W USB rail is 3.6A at 5V, so software moves only one servo at a time.
- Button LED uses that same separate 5V rail, not the Pi 5V or 3.3V pins. Button switch uses GPIO and common ground.
- Amplifier can share Pi 5V; budget extra current at loud playback.
- OTG hub and USB mic take USB power from the Pi USB data port through the hub.
- Display is still a major load. MVP display is the owned Hosyond 5-inch 1024x600 panel. Listing reports 2.3W. Outdoor brightness still matters; nits are unpublished.
- Rough always-on load: Pi + camera + Wi-Fi + audio about 4–7W, plus the 2.3W display. Keyboard and mouse are developer-only and are not part of the field load.
- Use the owned Paopaoyu P5 98Wh bank. 12W USB feeds the Pi. 18W USB is the separate four-servo and button-LED rail. USB-C is charge-in and PD-out on the same port.
- Stick with the owned 98Wh bank. Do not buy a replacement power bank for MVP.

## MVP Software Architecture Diagram
_Description:_ systemd starts the Python service on boot. The service reads the button, runs the slot, drives the display, servo, and audio cues, tracks stock and the total reward cutoff, writes a local event log, and serves a Flask phone-browser live view with synchronized microphone audio.

```mermaid
flowchart TB
  Boot[systemd on boot] --> App[Python service]
  subgraph app["Python service"]
    direction TB
    BtnIn[Button debounce]
    Slot[3x3 slot engine]
    Stock[Stock and cutoff]
    DispOut[Display states]
    AudioOut[Audio cues]
    ServoOut[Four-servo hopper dispense]
    FlaskApp[Flask live-view server]
    CamOut[picamera2 live view]
    MicOut[Mic audio sync]
    Log[Local event log]
  end
  App --> BtnIn
  BtnIn --> Slot
  Slot --> Stock
  Slot --> DispOut
  Slot --> AudioOut
  Stock --> ServoOut
  App --> FlaskApp
  FlaskApp --> CamOut
  FlaskApp --> MicOut
  Slot --> Log
  CamOut --> Phone[Phone browser]
  MicOut --> Phone
```

Software pieces:
- Raspberry Pi OS
- Python service: debounce button, spin 3x3 reels, apply `win_rate`, detect row and column wins, highlight winning cells, play audio cues, dispense, track stock and total rewards
- Flask serves the MVP phone live view and synchronized microphone audio on local Wi-Fi or a Pi hotspot
- Config values for `win_rate`, `total_reward_cutoff`, `roll_limit`, and the pace of a round
- `src/machine/slot_game/timeline.py` times the start animation, end animation, and roll count for both picture and sound
- During a round the button is locked; extra presses play the busy sound and are logged; presses during the roll count are only logged
- `picamera2` / libcamera live view reachable from a phone browser through Flask, with synchronized microphone audio
- Display assets for the four foods, win outline, lose, and out-of-food states
- Audio assets for spin, column stop, winning line, lose, reward drop, busy, out-of-food, start, roll count, and end
- Local event log: timestamp, grid result, winning lines, foods dispensed, remaining stock, total rewards, rolls left, locked-button presses

## Slot Win Diagram
_Description:_ A button press starts a round only when rolls are left, at least two foods are in stock, and total rewards are under the cutoff. Columns spin vertically. Wins are 3 matching symbols in a row or a column. Each winning line is outlined with a continuous rectangle, then the matched foods dispense. Audio cues follow spin, stop, win, and drop.

```mermaid
flowchart TB
  Boot[Start animation and sound] --> Count[Count out rolls left with button locked]
  Count --> Idle[Idle screen columns still]
  Idle --> Press[Crow presses button]
  Press --> Spin[Spin 3 columns vertically with spin sound]
  Spin --> StopSnd[Play column-stop sounds]
  StopSnd --> Check[Check 3 rows and 3 columns]
  Check --> Win{Any 3-in-a-line?}
  Win -->|No| Lose[Red X on dark screen with lose sound]
  Win -->|Yes| Highlight[Outline each winning line and play a win sound per line]
  Highlight --> Square[Large square per winning line on dark screen]
  Square --> Dispense[Dispense each winning food and play drop sound]
  Dispense --> Update[Decrement stock and add to total rewards]
  Update --> Recheck{No rolls left, cutoff reached, or fewer than two foods left?}
  Lose --> Recheck
  Recheck -->|No| Count
  Recheck -->|Yes| End[End animation and sound]
  End --> Stopped[Stopped: later presses do not spin]
```

Slot rules:
- Grid is 3x3. Each column animates as a vertical reel.
- Columns stay stationary while idle.
- Valid MVP wins: 3 identical symbols in row 1, row 2, row 3, column 1, column 2, or column 3.
- Diagonals never win in MVP. Later app settings may enable diagonal wins.
- Slot symbols are the four foods. (Assumption)
- `win_rate` is a single editable setting that controls how often a spin produces at least one winning line. Default is 75.
- `total_reward_cutoff` is a single editable setting that caps how many servings the machine may dispense in a session. It is 40, the full stock, so the rolls run out before the food does.
- One spin may contain more than one winning line and may award more than one food.
- Each winning line awards one serving of the matched food. A multi-food win adds more than 1 to total rewards.
- One serving is 2 blueberries, 2 mealworms, 1 grape, or 1 peanut. The hopper metering pocket sets that count.
- Each winning line is shown by a continuous rectangle around those three cells, in its own color. After that, one large square per winning line shows the food won on a darkened screen.
- A loss shows a large red X on a darkened screen and plays a bad-news sound.
- After a win, stock for each awarded food decreases by the number of servings dispensed.
- Each food starts with 10 servings. The machine can award the same food 10 times in a row.
- A food that reaches 0 no longer appears on the reels, and a spin never shows a win that needs more servings than are left.
- If fewer than two foods remain, further spins and dispenses stop.
- If total dispensed servings reach `total_reward_cutoff`, further spins stop even if food remains. A multi-line win that passes the cutoff still pays in full.
- `roll_limit` is a single editable setting for the rolls in a session, 10 for now. Rolls left are always on screen and are counted out before each roll is allowed.
- Boot plays a start animation and sound. The end of a session plays an end animation and sound.
- When stopped, a later button press shows a crow-readable out-of-food visual and sound and does not spin or dispense. If the rolls ran out while food remains, the end screen stays up instead.
- During a round, extra button presses play the busy sound and do not start another round.

## Enclosure and Mechanism
- User designs and assembles the prototype enclosure with a crow-usable opening. Enclosure parts are printed through the library 3D-printing service and paid at print time.
- Large arcade-style button on the crow side of the enclosure.
- Microphone and speaker near the outer crow-facing edge, not buried in plastic.
- Finished prototype keeps wiring enclosed and moving parts free of pinch hazards. (Assumption)
- Prototype electronics use modules and a breadboard.
- Four foods, four hoppers, four LFD-01M-class servos. One servo per food. The owned LFD-01M is one of the four; three more of that class are required.
- Each hopper has a metering pocket. At rest the pocket sits under the hopper and fills. The servo moves the pocket away, a shutter covers the hopper so bulk food stays in storage, the pocket dumps to the crow tray, then the pocket returns and refills.
- Do not open the hopper straight to the crow. A timed gate is not the meter.
- The crow tray stays open. There is no fifth door servo.
- `dispense(food)` moves only that food's servo through fill, dump, and return. Move only one servo at a time.
- Default PWM GPIO: peanuts 12, blueberries 13, grapes 16, mealworms 20. Keep button GPIO 17 and I2S 18/19/21.

## Owned Hardware and Compatibility
Owned:
- Raspberry Pi Zero 2 W, headerless
- Camera Module 3 Wide
- Pi Zero camera cable, 22-pin to 15-pin
- microSD card, 32GB+
- Hiwonder LFD-01M 14g servo, 4.8–6V, stall up to 1.1A. Three more LFD-01M-class servos are required, one per remaining food.
- Paopaoyu P5 98Wh / 27000mAh power bank
- Hosyond 5-inch 1024x600 HDMI display
- GPIO header, VCE mini-HDMI adapter, MAX98357A amp, speakers, OTG hub, breadboards, jumper wires, soldering station, M3 nuts, 60mm arcade button, USB-A servo pigtails, M3 heat-set inserts, Craftsman drill kit, NewTH USB mic, and USB-A extension cable
- Keyboard and mouse, developer-only

Compatibility:
- Solder a 40-pin GPIO header (developer setup)
- Camera Module 3 Wide needs a Pi Zero 22-to-15 pin cable; the module does not include it. That cable is already owned.
- Pi Zero 2 W has mini-HDMI and one USB OTG port
- Do not power any servo from the Pi 5V pin
- Do not power the button LED from the Pi 5V or 3.3V pins
- Button LED uses the separate 5V rail; button switch uses GPIO; all grounds are common
- I2S amplifier uses GPIO 18, 19, and 21; microphone must not collide with those pins
- Hopper-gate servo PWM defaults: peanuts 12, blueberries 13, grapes 16, mealworms 20; button stays on GPIO 17
- Pi Zero 2 W USB data port takes the OTG hub. The USB microphone plugs into that hub through the USB-A extension cable
- Flask is the MVP live-view server
- Camera is rated 0–50°C dry; sessions assume daytime and fair weather
- Keyboard, mouse, OS flashing, soldering, and SD flashing are developer setup

## Later Design
These pieces belong in the full machine. The phone app and recording folders are implemented on 1.2.0. Hardware hardening stays later. Stories US-L01–US-L24.

### Mobile app
The Flutter app in `src/mobile/` is the operator phone app.
- Live view with auto-connect, Try Again, manual Connect, Feed Now, recording, and a logs overlay
- Record start/stop, file manager, combined video, and folder delete
- Settings for presets, `button_action`, foods, `pay_food`, win rate, timings, play flags, and sounds
- Health check with part logs on the Health page, including the Raspberry Pi
- Days calendar with month switching and day notes
- Passworded Pi Wi-Fi; operator-only SSH; app stores a private key
- SQLite on the Pi

### Multi-camera and recording (later)
- USB hub for extra cameras; second Pi if Zero 2 W cannot keep FPS
- App selects the main view
- One record action captures all views plus mic, speaker output, screen recording, and logs into a named folder
- Folder preview from the main recording; video/screen previews; generic icons for audio and logs
- Rename folders and files; sort by created or updated, asc or desc
- Speaker-output file stored so it can sync with video
- Files are named `main_camera.avi`, `main_camera_still.jpg`, `usb_camera.avi`, `usb_camera_still.jpg`, `game_display.avi`, `game_display_still.jpg`, `microphone.wav`, `speaker_audio.wav`, `speaker_cues.jsonl`, `machine_logs.jsonl`, and `recording.json`; older folders keep their short names

### Custom PCB and charge port (later)
- Replace breadboard wiring after the prototype mechanism and pin map are stable
- PCB carries GPIO, button, four servo PWM lines, separate 5V servo rail, audio, and mic
- Forward-facing USB-C charge port

### Operator control (later)
- Wi-Fi connect, then VNC or keyboard/mouse to show and control the Pi desktop on the machine display
- Operator-only power toggle with a clear on/off state

### Field hardening (later)
- Survives apartment-to-car-to-ground carry, rotation, and shake without spilling food or lodging the dispense path
- Stable on small inclines; portable; cleanable without damaging internals
- Human-openable for sanitize, restock, and debug; crows cannot pry into stored food
- Dispensed food easy for a crow to take; safe for crows and operator
- Works in Texas heat
- Reliable crow button press and reliable dispense

### Other later growth
- Weatherproof commercial enclosure or IP-rated arcade button
- Cloud upload, crow-detection ML
