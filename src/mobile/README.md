# CrowFeed phone app

A Flutter app for iPhone and Android. Only the structure exists so far: five placeholder screens that do not talk to the machine yet. The app is later work, not part of the MVP.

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
