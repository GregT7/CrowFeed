# CrowFeed phone app

A Flutter app for iPhone and Android. Live connects to the machine's IP address and then opens Main View, which streams the game display or a camera and plays the microphone. The controls in the bottom-left corner toggle sound, pick another view, and start or stop recording; swipe left to hide them and right to show them. Recordings lists saved recordings, plays each one inline with a scrub bar, opens any of its files, and can rename and sort them, export their files to the phone, and combine their tracks into one video saved to Photos. Logs shows machine events in a filterable table, and Health links each part to its logs. Settings changes the game rules and limits, shows current food stock, picks the default main view, stores the machine Wi-Fi password and an SSH private key on the phone, and opens an SSH terminal that logs into the machine with that key. The app is later work, not part of the MVP.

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
