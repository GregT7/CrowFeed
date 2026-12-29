# User Stories – CrowFeed

Stories describe what the operator and the crow-facing machine need. MVP stories are the finish line. Later stories belong to the full design. Requirements in [`mvs.md`](mvs.md) and [`req.md`](req.md) reference these IDs.

## MVP stories

### US-M01
As the operator, I want a 3D-printed enclosure with a crow-usable opening so the prototype can present food outdoors.

### US-M02
As a crow, I want a large arcade button I can press so I can start a round.

### US-M03
As a crow, I want the display to show idle, spin, win, lose, and out-of-food so I can see what the machine is doing.

### US-M04
As the operator, I want a portable rechargeable machine that stays on while switched on so a field session can run from the battery.

### US-M05
As the operator, I want a ~5-inch HDMI display so the MVP screen fits the portable machine.

### US-M06
As a crow, I want a button press to spin a 3x3 slot with vertical columns, and I want the columns to stay still while idle.

### US-M07
As a crow, I want a row or column of three matching foods to count as a win, with a continuous rectangle around the winning cells, and I want more than one food to be winnable in one spin. Diagonals do not win in MVP.

### US-M08
As the operator, I want `win_rate` to be easy to edit so I can control how often a spin wins.

### US-M09
As the operator, I want peanuts, blueberries, grapes, and mealworms, each stocked for 10 servings, so the same food can be awarded 10 times in a row and a session ends when its rolls run out.

### US-M10
As the operator, I want an empty food to leave the reels, I want the machine to stop when fewer than two foods remain or `total_reward_cutoff` is reached, and I want a later button press to show a crow-readable out-of-food visual without spinning or dispensing.

### US-M11
As a crow, I want a win to open and dispense the matching food, preferring the owned servo.

### US-M12
As the operator, I want to watch the Camera Module 3 Wide live from my phone over Wi-Fi, served by Flask on the Pi.

### US-M13
As the operator, I want microphone audio to play in sync with the live view so I can hear the crows while I watch.

### US-M14
As a crow, I want a speaker and amplifier so I can hear game cues.

### US-M15
As a crow, I want a slot-machine sound while columns rotate, and a sound when each column stops.

### US-M16
As a crow, I want a sound for each winning line, and a sound when rewards drop.

### US-M17
As a crow, I want the button to lock during a round and play a unique busy sound so I know to wait.

### US-M18
As a crow, I want a distinct out-of-food sound with the out-of-food visual when the machine is stopped.

### US-M19
As the operator, I want the microphone and speaker near the outer crow-facing edge so audio stays clean.

### US-M20
As the operator, I want MVP to stay on one CSI camera, Flask phone-browser live view, modules, and a breadboard, with no custom app or PCB yet.

### US-M21
As a crow, I want to see how many rolls are left and hear one sound for each before every roll, so I know how much play remains. During the count the button does nothing and makes no sound, but the press is logged.

### US-M22
As a crow, I want a start animation and sound when the machine boots, and an end animation and sound when the last roll is used, so I know when play begins and ends.

### US-M23
As a crow, I want a win to show the food I won in a large square, and a loss to show a large red X with a bad-news sound, so I can tell the results apart at a glance.

### US-M24
As the operator, I want to mute the game sounds so I can test quietly.

## Later stories

### US-L01
As the operator, I want a mobile app that connects over Wi-Fi and shows the live view.

### US-L02
As the operator, I want multiple cameras and a way to choose which view is main in the app.

### US-L03
As the operator, I want one record button that starts recording and a second press that stops it, capturing every camera view.

### US-L04
As the operator, I want each recording stored as a folder whose icon is a still from the main recording.

### US-L05
As the operator, I want that folder to hold each camera recording, microphone, speaker output, screen recording, and logs, with speaker audio stored so it can sync to the video.

### US-L06
As the operator, I want to rename each folder and each file.

### US-L07
As the operator, I want to sort by creation time or last update, ascending or descending, with screenshot previews for video and generic icons for audio and logs.

### US-L08
As the operator, I want an app settings screen for `win_rate`, food selection, winning rules including vertical, horizontal, and diagonal, and `total_reward_cutoff`.

### US-L09
As the operator, I want an optional auto-combined export where I choose which sources to combine.

### US-L10
As the operator, I want a passworded Pi Wi-Fi network, operator-only SSH, and a way to enter a new SSH private key in the app.

### US-L11
As the operator, I want session data stored in SQLite on the Pi.

### US-L12
As the operator, I want live, filterable logs in the app, including Pi temperature, free memory, and events.

### US-L13
As the operator, I want a startup health test with green check or red X per part, and those icons should filter the logs. Setup should also show visual and log output so I can confirm each part works.

### US-L14
As the operator, I want a custom PCB and a forward-facing USB-C charge port.

### US-L15
As the operator, I want to connect over Wi-Fi and show or control the Pi desktop on the machine display with VNC, or with keyboard and mouse.

### US-L16
As the operator, I want to carry the machine from the apartment to the car to the ground, including rotation and shake, without breakage, spilled food, or a jammed dispense path.

### US-L17
As the operator, I want the machine to sit stably on small inclines, stay easy to carry, and be cleanable without damaging internals.

### US-L18
As the operator, I want to open, sanitize, restock, and debug the food storage and dispense parts easily.

### US-L19
As the operator, I want crows unable to pry into stored food, dispensed food easy for a crow to take, and the machine safe for crows and for me.

### US-L20
As the operator, I want the machine to work in Texas heat.

### US-L21
As the operator, I want to be the only one who can toggle power, and I want on/off state easy to see so I can conserve battery.

### US-L22
As the operator, I want to turn the roll count on or off after setup, and choose whether it counts remaining or completed rolls. Counting remaining rolls is already MVP in US-M21.

### US-L23
As a crow, I want the button to be easy and reliable to press.

### US-L24
As the operator, I want the dispense system to be highly reliable.
