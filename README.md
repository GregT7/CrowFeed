# CrowFeed

CrowFeed is a crow-operated 3x3 slot machine. A button press spins four food symbols, row or column wins highlight and dispense a serving, and a phone browser can watch the live camera with microphone audio.

This repository contains the MVP Python service and the start of a phone app. Hardware assembly notes live in `spec/`. Pi install notes live in `deploy/README.md`.

## Layout

```
src/machine/         the machine's Python program
  main.py            starts everything and runs the game loop
  config.py          reads config.json
  assets.py          names and paths of the art and sounds
  hardware.py        picks the real Pi devices or the mocks
  generate_assets.py makes the files in assets/
  slot_game/         the slot: rules, stock, rolls, and the pygame drawing
  live_view/         the Flask site that streams the cameras and mic, and records them
  network/           passworded hotspot and operator-only SSH helpers
  pi/                the real display, speaker, camera, mic, button and servo
src/mobile/          the Flutter phone app; live view, recordings, logs, health, and settings
test/                tests, run in number order
  mocks/             stand-ins for the Pi devices, used by --mock and the tests
assets/              art and sounds
deploy/              Pi install notes and the systemd unit
spec/                MVP scope, design and decisions
```

The slot game and the live view do not use each other. `test/00_structure.py` checks that.

## What the MVP software does

- 3x3 slot, vertical column spin, idle columns stay still
- Wins are three matching foods in a row or a column; diagonals never win
- Editable `win_rate` (0-100) and `total_reward_cutoff` in `config.json`
- Each food starts with 10 servings, enough that a session ends when its rolls run out; a food that does run out leaves the reels
- As safety limits, rounds also stop at the cutoff or when fewer than two foods are left; a multi-line win always pays in full, even past the cutoff
- Each session has `roll_limit` rolls, shown as coins in the header and counted out before every roll
- Start animation and sound on boot, end animation and sound after the last roll
- Busy lock during a round, JSONL event log, out-of-food visual and sound
- Flask phone live view with synced mic audio
- systemd unit so the Pi starts the service on boot

## Windows bench run

```powershell
python -m pip install -r requirements.txt
python src/machine/main.py --mock
```

The mock window shows the slot. Press **SPACE** to spin. Press **M** to mute or unmute the game sounds. Press **ESC** or **Q** to quit.

Phone live view while that process is running: [http://127.0.0.1:5000/](http://127.0.0.1:5000/). After Start live view, Record starts a recording and a second press stops it. Mock mode on this laptop records both mock cameras and the mic.

Bench helpers:

```powershell
python src/machine/main.py --mock --win-rate 0
python src/machine/main.py --mock --win-rate 100 --cutoff 2
python src/machine/main.py --mock --force-grid peanuts,peanuts,peanuts,blueberries,grapes,mealworms,grapes,mealworms,blueberries
```

`--force-grid` also accepts a JSON 3x3 array. `--cutoff` overrides `total_reward_cutoff` and `--rolls` overrides `roll_limit` for that run.

Headless mock (no window):

```powershell
$env:CROWFEED_HEADLESS = "1"
python src/machine/main.py --mock --headless --no-flask
```

## Config

Edit `config.json`:

- `win_rate` default `75`
- `total_reward_cutoff` default `40`: the full stock, so it does not end a session early
- `roll_limit` default `10`: rolls per session; restart the app for a new session
- `starting_stock` default `10`: servings loaded per food; raise it and the cutoff if you raise `roll_limit` or `win_rate`
- `backend`: `auto` (Pi devices on a Pi, mocks elsewhere), `mock`, or `pi`
- `spin_ms` default `7000`: when the first reel stops; `column_stop_gap_ms` default `2000`: time between reels stopping
- `result_pause_ms` default `2000`: pause after the last reel stops
- `result_hold_ms` default `6000`: how long the losing screen stays up
- `drop_gap_ms` default `2000`: time between food drops on a multi-line win
- `win_highlight_ms` default `6000`: how long the winning line shows before the popup
- `win_popup_ms` default `10000`: how long the winning food square stays up
- `mute` default `false`: start with game sounds off (same as `--mute`)
- Start, end and roll-count timing lives in `src/machine/slot_game/timeline.py`; after a change, run `python src/machine/generate_assets.py --timed` to rebuild the matching sounds
- `flask_port` default `5000`
- `log_path` default `logs/events.jsonl`

## Tests

Run the incremental suite from the repo root:

```powershell
python test/run_all.py
```

That runs `test/00_structure.py` through `test/10_full_mock_session.py` and `test/13_wifi_ssh.py`, and stops at the first failure. Order and purpose are listed in `test/README.md`.

Pi hardware smoke (skips automatically off-Pi):

```powershell
python test/11_pi_smoke.py
```

That smoke test opens every device together. It does not move the servo or wait for a button press. For bring-up, check one part at a time:

```powershell
python test/12_pi_parts.py
```

On this PC, dry-run that checker with `--mock --yes`.

## Phone app

The app is later work, not part of the MVP. See `src/mobile/README.md` to run and test it.

## Raspberry Pi

Follow `deploy/README.md` for packages, the MAX98357A I2S overlay on GPIO 18/19/21, `picamera2`, the USB mic, and the systemd unit. On the Pi:

```bash
python3 src/machine/main.py
```

`backend` can stay `auto`. Use `--mock` only for a hardware-free dry run.
