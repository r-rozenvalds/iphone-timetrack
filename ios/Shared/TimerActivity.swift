import ActivityKit
import AppIntents
import Foundation

// Compiled into both the app and the LiveActivity extension.

struct TimerAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    /// Set once the session has been stopped; nil while it runs.
    var endedAt: Date?
    /// Set while paused.
    var pausedAt: Date?
    /// Length of the pauses that are over.
    var pausedSeconds: Double = 0
  }

  var sessionId: Int
  var name: String
  var emoji: String
  /// 0xRRGGBB
  var color: Int
  var startedAt: Date
  /// Time put into this hobby before this session.
  var previousSeconds: Double
  /// The milestones around the current total.
  var milestoneFrom: Double
  var milestoneTo: Double
}

extension TimerAttributes {
  /// Where a timer without pauses would have started; the ticking text and bar count from here.
  func effectiveStart(_ state: ContentState) -> Date {
    startedAt.addingTimeInterval(state.pausedSeconds)
  }

  /// The worked time when it stands still (paused or stopped); nil while it ticks.
  func frozenSeconds(_ state: ContentState) -> Double? {
    guard let at = state.endedAt ?? state.pausedAt else { return nil }
    // Whole seconds, rounded down like the app's clock; the formatter would round 10.7 s up to 11.
    let milliseconds = (at.timeIntervalSince(effectiveStart(state)) * 1000).rounded()
    return max(0, (milliseconds / 1000).rounded(.down))
  }
}

/// Buttons tapped outside the app, kept in order until the Dart side has written them to the database.
enum PendingActions {
  private static let key = "pendingActions"
  private static let lock = NSLock()

  static func add(_ kind: String, sessionId: Int, at date: Date) {
    lock.withLock {
      let action: [String: Any] = [
        "id": UUID().uuidString, "kind": kind, "sessionId": sessionId, "atMs": milliseconds(date), "source": "app",
      ]
      UserDefaults.standard.set(read() + [action], forKey: key)
    }
  }

  static func all() -> [[String: Any]] {
    lock.withLock { read() }
  }

  static func remove(ids: [String]) {
    lock.withLock {
      UserDefaults.standard.set(read().filter { !ids.contains($0["id"] as? String ?? "") }, forKey: key)
    }
  }

  private static func read() -> [[String: Any]] {
    UserDefaults.standard.array(forKey: key) as? [[String: Any]] ?? []
  }

  static func milliseconds(_ date: Date) -> Int {
    Int((date.timeIntervalSince1970 * 1000).rounded())
  }
}

extension Date {
  /// The database stores milliseconds, so the lock screen uses the same precision.
  static var nowInMilliseconds: Date {
    Date(timeIntervalSince1970: Double(PendingActions.milliseconds(Date())) / 1000)
  }
}

extension Notification.Name {
  static let timerChangedFromActivity = Notification.Name("timerChangedFromActivity")
}

/// The Stop button. A LiveActivityIntent runs in the app's process without opening the app, so the app's own
/// UserDefaults are enough and no App Group is needed. The end time also goes into the activity's state, which the
/// app can read as a fallback should iOS run the intent in the extension instead.
struct StopTimerIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Stop timer"
  static var isDiscoverable: Bool = false

  @Parameter(title: "Session")
  var sessionId: Int

  init() {}

  init(sessionId: Int) {
    self.sessionId = sessionId
  }

  func perform() async throws -> some IntentResult {
    let now = Date.nowInMilliseconds
    PendingActions.add("stop", sessionId: sessionId, at: now)
    for activity in Activity<TimerAttributes>.activities where activity.attributes.sessionId == sessionId {
      var state = activity.content.state
      // Stopping while paused ends the session where the pause began.
      state.endedAt = state.pausedAt ?? now
      state.pausedAt = nil
      await activity.end(
        ActivityContent(state: state, staleDate: nil),
        dismissalPolicy: .after(now.addingTimeInterval(10 * 60))
      )
    }
    await MainActor.run {
      NotificationCenter.default.post(name: .timerChangedFromActivity, object: nil)
    }
    return .result()
  }
}

/// The Pause and Continue button. `pause` says which one was drawn, so a double tap cannot undo itself.
struct PauseTimerIntent: LiveActivityIntent {
  static var title: LocalizedStringResource = "Pause or continue timer"
  static var isDiscoverable: Bool = false

  @Parameter(title: "Session")
  var sessionId: Int

  @Parameter(title: "Pause")
  var pause: Bool

  init() {}

  init(sessionId: Int, pause: Bool) {
    self.sessionId = sessionId
    self.pause = pause
  }

  func perform() async throws -> some IntentResult {
    let now = Date.nowInMilliseconds
    PendingActions.add(pause ? "pause" : "resume", sessionId: sessionId, at: now)
    for activity in Activity<TimerAttributes>.activities where activity.attributes.sessionId == sessionId {
      var state = activity.content.state
      if pause, state.pausedAt == nil {
        state.pausedAt = now
      } else if !pause, let pausedAt = state.pausedAt {
        state.pausedSeconds += max(0, now.timeIntervalSince(pausedAt))
        state.pausedAt = nil
      } else {
        continue
      }
      await activity.update(ActivityContent(state: state, staleDate: nil))
    }
    await MainActor.run {
      NotificationCenter.default.post(name: .timerChangedFromActivity, object: nil)
    }
    return .result()
  }
}
