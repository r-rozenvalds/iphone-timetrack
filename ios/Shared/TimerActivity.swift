import ActivityKit
import AppIntents
import Foundation

// Compiled into both the app and the LiveActivity extension.

struct TimerAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    /// Set once the session has been stopped; nil while it runs.
    var endedAt: Date?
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

/// The stop made on the lock screen, kept until the Dart side has written it to the database.
enum PendingStop {
  private static let key = "pendingStop"

  static func save(sessionId: Int, at date: Date) {
    UserDefaults.standard.set(["sessionId": sessionId, "endMs": milliseconds(date)], forKey: key)
  }

  static func load() -> [String: Any]? {
    UserDefaults.standard.dictionary(forKey: key)
  }

  static func clear(sessionId: Int) {
    if load()?["sessionId"] as? Int == sessionId {
      UserDefaults.standard.removeObject(forKey: key)
    }
  }

  static func milliseconds(_ date: Date) -> Int {
    Int((date.timeIntervalSince1970 * 1000).rounded())
  }
}

extension Notification.Name {
  static let timerStoppedFromActivity = Notification.Name("timerStoppedFromActivity")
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
    let now = Date()
    PendingStop.save(sessionId: sessionId, at: now)
    for activity in Activity<TimerAttributes>.activities where activity.attributes.sessionId == sessionId {
      await activity.end(
        ActivityContent(state: TimerAttributes.ContentState(endedAt: now), staleDate: nil),
        dismissalPolicy: .after(now.addingTimeInterval(10 * 60))
      )
    }
    await MainActor.run {
      NotificationCenter.default.post(name: .timerStoppedFromActivity, object: nil)
    }
    return .result()
  }
}
