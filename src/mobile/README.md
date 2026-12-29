# CrowFeed phone app

A Flutter app for iPhone and Android. Live view shows the machine's cameras and plays its microphone after you enter the machine address. When the machine lists more than one camera, Live view lets you pick the main view. While watching, Record starts the machine recorder and a second press stops it. Recordings lists saved folders, starts and stops a recording, and can rename and sort them. Logs and Health talk to the machine. Settings changes machine win rate, foods, rules, and cutoff, and stores the machine Wi-Fi password and an SSH private key on the phone. Live view also has a dummy picture. The app is later work, not part of the MVP.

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
