# CrowFeed phone app

A Flutter app for iPhone and Android. Live auto-connects to CrowFeed on the current Wi-Fi, then opens Main View, which streams the game display or a camera and plays the microphone. If auto-connect fails, Try Again repeats that search. A manual Machine IP Address field connects only when Connect is tapped or that field is submitted. The controls in the bottom-left corner toggle sound, pick another view, start or stop recording, Feed Now, and a logs overlay with session stats. Swipe left to hide them and right to show them. Feed Now stays disabled while a drop is running and for 3 seconds after. Recordings lists saved recordings, plays each one inline with a scrub bar on the picture, opens any of its files, and can rename, sort, export, combine into a video saved to Photos, and delete a finished folder. Logs shows machine events in a filterable table. Days is a feeding calendar with month arrows and a note for each day. Health checks each part, including the Raspberry Pi, and opens that part’s logs on the Health page. Settings fills Tray, Button Pay, Short Slot, Full, or Custom, explains each mode, changes the game rules and limits, shows current food stock, picks the default main view, stores the machine Wi-Fi password and an SSH private key on the phone, and opens an SSH terminal that logs into the machine with that key.

Each screen has its own folder in `lib/`. `lib/app.dart` holds the bottom navigation bar, `lib/theme.dart` holds the pixel-art look, and `lib/cache.dart` saves machine data on the phone.

Run these from `src/mobile`:

```powershell
flutter run
flutter analyze
flutter test
```

iPhone builds need a Mac. `.cursor/environment.json` sets up a macOS cloud agent that can build the app and open it in the iOS Simulator:

```bash
~/flutter/bin/flutter build ios --simulator
```

The live view talks to the machine over `http://` on the local network. iOS allows that for local addresses, and Android allows cleartext HTTP.

To sign and upload a TestFlight build from the macOS cloud agent, after the App Store Connect secrets are set:

```bash
bash deploy/upload_testflight.sh --check
bash deploy/upload_testflight.sh
```
