# CrowFeed Pi install notes

These notes are for the Raspberry Pi Zero 2 W. They do not change a machine by themselves. Apply only the steps you choose on the Pi.

The MVP software starts with systemd on boot, runs the 3x3 slot app on the HDMI display, and serves the Flask phone live view with synchronized USB-mic audio.

## 1. Copy the project

Put this repository on the Pi, for example:

```bash
cd /home/pi
# copy or clone CrowFeed so the tree is /home/pi/CrowFeed
cd /home/pi/CrowFeed
```

If the checkout lives somewhere else, edit `WorkingDirectory` and `ExecStart` in `deploy/crowfeed.service` to match.

## 2. OS packages

Raspberry Pi OS already includes many of these. Install what is missing:

```bash
sudo apt update
sudo apt install -y python3-pip python3-pygame python3-gpiozero python3-picamera2 \
  python3-pil python3-numpy python3-flask alsa-utils portaudio19-dev ffmpeg
```

`ffmpeg` combines a recording's tracks into one MP4 for the phone app.

`picamera2` is provided by Raspberry Pi OS packages. Prefer the apt package over a random pip build.

## 3. Python packages

From the repo root:

```bash
python3 -m pip install -r requirements.txt
python3 -m pip install -r requirements-pi.txt
```

`requirements-pi.txt` lists `gpiozero`, `picamera2`, and `sounddevice`. `pyaudio` is an optional mic fallback if `sounddevice` cannot open the USB mic.

## 4. Camera

Enable the CSI camera if the image does not already have it:

```bash
sudo raspi-config
# Interface Options -> Camera -> Enable
```

Confirm Camera Module 3 Wide with the 22-to-15 pin Zero cable. Then:

```bash
libcamera-hello --list-cameras
```

The Flask live view uses `picamera2`. Keep the camera dry; it is rated 0-50 C.

## 5. I2S overlay for MAX98357A (GPIO 18 / 19 / 21)

Speaker cues go through the MAX98357A I2S amp. Do not put the USB microphone on those pins.

Edit the boot config. On Bookworm that file is `/boot/firmware/config.txt`. On older images it is `/boot/config.txt`.

Add:

```
dtparam=i2s=on
dtoverlay=max98357a
```

If that overlay is missing on the image, this alternative is commonly used:

```
dtparam=i2s=on
dtoverlay=hifiberry-dac
```

Wiring, with common ground:

| Pi | MAX98357A |
| --- | --- |
| GPIO 18 | BCLK |
| GPIO 19 | LRCLK / LRC |
| GPIO 21 | DIN |
| 5V | VIN |
| GND | GND |
| amp + / - | 4 ohm 3W speaker |

Reboot after changing the overlay. Then list ALSA cards:

```bash
aplay -l
```

The I2S card is often `hw:1,0` or `plughw:1,0`. If the index differs, run `python3 src/machine/config.py audio_device=plughw:2,0` with the right card. The Pi audio code defaults to `plughw:1,0`.

## 6. USB microphone

The NewTH USB mic plugs into the MakerSpot OTG hub, and the hub plugs into the Pi USB **data** port, not PWR IN. Use the USB-A extension so the mic can sit at the crow-facing edge.

```bash
arecord -l
lsusb
```

The mic path must stay off GPIO 18/19/21.

## 7. GPIO

- Arcade button switch: GPIO 17 to GND, internal pull-up (the `button_gpio` setting)
- Four hopper-gate servo PWM pins in `servo_gpio`: peanuts 12, blueberries 13, grapes 16, mealworms 20. Keep I2S pins 18/19/21 free
- Button LED power comes from the separate 5V rail, not the Pi 5V pins
- All four servo 5V leads come from that separate 18W rail, with common ground. Never Pi 5V
- Move only one servo at a time. 18W USB is 3.6A at 5V; one LFD-01M stall is up to 1.1A
- Each `dispense(food)` fills that hopper's metering pocket, dumps it to the open crow tray, then returns the pocket. The crow tray has no fifth door servo

## 8. Config

Settings live in the `settings` table of `data/crowfeed.sqlite`. If you are updating an older install, keep a copy of its `config.json` and put it back in the repo root before the first start, so its settings are imported.

Show or change settings without rewriting the app, then restart the service:

```bash
python3 src/machine/config.py
python3 src/machine/config.py win_rate=60 servo_gpio.peanuts=12
```

- `win_rate` (0-100)
- `total_reward_cutoff`
- `backend`: `auto` on the Pi, or `pi` to force hardware
- `flask_host` / `flask_port` (default `0.0.0.0:5000`)

Bench helpers for a keyboard session:

```bash
python3 src/machine/main.py --win-rate 100 --cutoff 10
python3 src/machine/main.py --force-grid peanuts,peanuts,peanuts,blueberries,grapes,mealworms,grapes,mealworms,blueberries
```

## 9. systemd on boot

```bash
sudo cp deploy/crowfeed.service /etc/systemd/system/crowfeed.service
sudo systemctl daemon-reload
sudo systemctl enable --now crowfeed.service
sudo systemctl status crowfeed.service
```

The unit runs `python3 src/machine/main.py` from the project directory. After boot, the HDMI display should show the idle 3x3 slot, and a phone on the same Wi-Fi can open `http://<pi-ip>:5000/`.

Useful commands:

```bash
sudo systemctl restart crowfeed.service
sudo journalctl -u crowfeed.service -f
```

Change `User=pi` and `/home/pi/CrowFeed` if the Pi account or path is different.

## 10. Smoke check on the Pi

Stop the slot app first if it is running, because the checker and the smoke test need the display, camera, and GPIO:

```bash
sudo systemctl stop crowfeed.service
```

Check one part at a time during bring-up. This script moves each hopper-gate servo, or the bank one food at a time, and waits for a button press:

```bash
python3 test/12_pi_parts.py
```

Retest a single part with `--part display`, `speaker`, `button`, `camera`, `mic`, or `servo`.

Then run the all-at-once smoke test:

```bash
python3 test/11_pi_smoke.py
```

The smoke test constructs the real button, servo bank, display, audio, camera, and mic, shows idle, grabs one camera frame and one mic chunk, and polls the button once. It does not move the servos or wait for a button press. Off-Pi both scripts skip and exit 0.

## 11. Passworded Wi-Fi hotspot

The Pi can host its own WPA2 network so the phone does not need another router. Pick an SSID and a password of 8 to 63 characters. Do not put the password on the command line, in git, or in logs.

On the Pi, from the repo root:

```bash
# Password is read from the environment or a hidden prompt.
export CROWFEED_WIFI_PASSWORD
sudo -E python3 src/machine/network/setup_cli.py hotspot --ssid CrowFeed
unset CROWFEED_WIFI_PASSWORD
```

The same settings can be sent while CrowFeed is running:

- `GET /network/hotspot` — SSID, whether a password is set, and whether the hotspot is active. The password is not returned.
- `POST /network/hotspot` — JSON `{"ssid":"...","password":"..."}`. The response matches GET.

On a Windows bench the mock writes the request to `logs/hotspot.json` and reports status. It does not change the laptop Wi-Fi. `logs/` is gitignored.

A real Pi still needs NetworkManager (`nmcli`) and permission to bring the hotspot up. Until that runs on the Pi, the phone cannot join CrowFeed's own network.

## 12. Operator-only SSH

Only the operator should SSH. Turn password login off and install the operator **public** key. Keep the matching private key on the phone, in Settings. Open SSH Terminal there to run commands on the Pi with that key.

On the Pi:

```bash
sudo python3 src/machine/network/setup_cli.py ssh --public-key "ssh-ed25519 AAAA... operator"
```

That writes `/etc/ssh/sshd_config.d/crowfeed.conf` with password login disabled, reloads sshd, and appends the public key to `~/.ssh/authorized_keys`. Confirm you can still SSH with the key before you close the current session.

Machine endpoints, while CrowFeed is running:

- `GET /network/ssh` — whether password login is off and how many authorized keys are present
- `POST /network/ssh` — request operator-only SSH. A private key in the body is rejected.
- `POST /network/ssh/authorized_key` — JSON `{"public_key":"ssh-ed25519 ..."}`. Private keys are rejected.

On Windows the mock records the request under `logs/ssh_access.json` and does not change this PC's SSH service. Applying sshd config and `authorized_keys` still needs a real Pi.

## 13. Desktop and VNC

This needs Raspberry Pi OS with the desktop. In `sudo raspi-config`:

- System Options -> Boot / Auto Login -> Desktop Autologin
- Interface Options -> VNC -> Enable

Reboot, then connect from a VNC viewer to the Pi's address. `crowfeed.service` starts after the desktop and opens the game fullscreen inside it.

Press **F11** or **Ctrl+Alt+M** to minimize the game. Use Ctrl+Alt+M if the VNC viewer keeps F11 for itself. The game keeps running while minimized. Click CrowFeed in the taskbar to bring it back.
