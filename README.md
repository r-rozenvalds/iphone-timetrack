# Timetrack

A personal iPhone app that tracks time spent on hobbies, with a timer on the lock screen and in the Dynamic Island.
Built with Flutter on Windows; GitHub Actions makes the unsigned `.ipa`, which Sideloadly signs and installs.

- A running timer is a session row without an end time (`lib/store.dart`). Nothing runs in the background.
- `ios/LiveActivity` draws the lock screen and Dynamic Island. `ios/Shared` is compiled into the app and the extension.
- The Stop button runs `StopTimerIntent` in the app's process. The stop waits in UserDefaults until the app opens and
  `lib/tracker.dart` writes it to the database, so no App Group is needed.
- iOS ends a Live Activity after 8 hours. The session goes on, and opening the app shows the timer again.

Checks: `flutter analyze` and `flutter test`. Swift compiles only in CI.

When installing with Sideloadly, keep app extensions (do not remove PlugIns).
