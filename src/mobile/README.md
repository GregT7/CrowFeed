# CrowFeed phone app

A Flutter app for iPhone and Android. Live view shows the machine's camera and plays its microphone after you enter the machine address. Recordings, Logs, Health, and Settings are still placeholders. The app is later work, not part of the MVP.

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
