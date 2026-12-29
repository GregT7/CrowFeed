# CrowFeed phone app

A Flutter app for iPhone and Android. Live view shows the machine's camera and plays its microphone after you enter the machine address. Recordings lists saved folders, starts and stops a recording, and can rename and sort them. Logs, Health, and Settings currently show dummy data so those screens can be opened before the matching machine tickets are merged. Live view also has a dummy picture. The app is later work, not part of the MVP.

Each screen has its own folder in `lib/`. `lib/app.dart` holds the theme and the bottom navigation bar.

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
