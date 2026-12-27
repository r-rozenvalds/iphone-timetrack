# Timetrack

A personal iPhone app that tracks time spent on hobbies, with a timer on the lock screen and in the Dynamic Island.
Built with Flutter on Windows; GitHub Actions makes the unsigned `.ipa`, which Sideloadly signs and installs.

- A running timer is a session row without an end time (`lib/store.dart`). Nothing runs in the background.
- `ios/LiveActivity` draws the lock screen and Dynamic Island. `ios/Shared` is compiled into the app and the extension.
- The Pause/Continue and Stop buttons run intents in the app's process. Taps wait in UserDefaults until
  `lib/tracker.dart` writes them to the database, so no App Group is needed.
- Pauses are rows in `pauses` and never count towards a total.
- iOS ends a Live Activity after 8 hours. The session goes on, and opening the app shows the timer again.

- `lib/stats.dart` computes the overview (periods, comparisons, streaks); sessions are split at midnight.
- When a session ends anywhere, `Tracker.takeResult` gives the home screen its summary (milestone, goal, streak).
- Backups are JSON files (`Store.exportJson`), saved and picked by `ios/Runner/BackupPlugin.swift`.

Checks: `flutter analyze` and `flutter test`. Swift compiles only in CI.

When installing with Sideloadly, keep app extensions (do not remove PlugIns).
