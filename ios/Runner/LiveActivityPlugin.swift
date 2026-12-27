import ActivityKit
import Flutter
import Foundation

/// Channel `timetrack/activity`: shows the running session on the lock screen and in the Dynamic Island.
final class LiveActivityPlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "timetrack/activity", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(LiveActivityPlugin(), channel: channel)
    NotificationCenter.default.addObserver(
      forName: .timerChangedFromActivity, object: nil, queue: .main
    ) { _ in
      channel.invokeMethod("changed", arguments: nil)
    }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "dataDirectory":
      do {
        let url = try FileManager.default.url(
          for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        result(url.path)
      } catch {
        result(FlutterError(code: "io", message: error.localizedDescription, details: nil))
      }
    case "show":
      show(call.arguments as? [String: Any] ?? [:], result)
    case "hide":
      // A session stopped on the lock screen keeps its summary there for a few minutes.
      Self.end(where: Self.isLive)
      result(nil)
    case "pendingActions":
      result(Self.pendingActions())
    case "clearActions":
      PendingActions.remove(ids: call.arguments as? [String] ?? [])
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func isLive(_ activity: Activity<TimerAttributes>) -> Bool {
    activity.activityState == .active || activity.activityState == .stale
  }

  private static func end(where matches: (Activity<TimerAttributes>) -> Bool) {
    for activity in Activity<TimerAttributes>.activities where matches(activity) {
      enqueue { await activity.end(nil, dismissalPolicy: .immediate) }
    }
  }

  /// Runs ActivityKit calls one after another, so a quick pause and continue cannot arrive swapped.
  private static var last: Task<Void, Never>?
  private static func enqueue(_ work: @escaping () async -> Void) {
    let previous = last
    last = Task {
      await previous?.value
      await work()
    }
  }

  private static func pendingActions() -> [[String: Any]] {
    let actions = PendingActions.all()
    if !actions.isEmpty { return actions }
    // Fallback: a stop that only reached the activity itself.
    return Activity<TimerAttributes>.activities.compactMap { activity in
      guard let ended = activity.content.state.endedAt else { return nil }
      return [
        "id": "", "kind": "stop", "sessionId": activity.attributes.sessionId,
        "atMs": PendingActions.milliseconds(ended), "source": "activity",
      ]
    }
  }

  /// Makes sure exactly one activity is live: the given session's. Safe to call again for the same session.
  private func show(_ args: [String: Any], _ result: @escaping FlutterResult) {
    guard let id = args["sessionId"] as? Int,
      let name = args["name"] as? String,
      let emoji = args["emoji"] as? String,
      let color = args["color"] as? Int,
      let startMs = args["startMs"] as? Int,
      let previous = args["previousSeconds"] as? Int,
      let from = args["milestoneFrom"] as? Int,
      let to = args["milestoneTo"] as? Int,
      let pausedMs = args["pausedMs"] as? Int
    else {
      result(FlutterError(code: "args", message: "bad arguments", details: nil))
      return
    }
    Self.end { !($0.attributes.sessionId == id && Self.isLive($0)) }
    let state = TimerAttributes.ContentState(
      endedAt: nil,
      pausedAt: (args["pausedAtMs"] as? Int).map { Date(timeIntervalSince1970: Double($0) / 1000) },
      pausedSeconds: Double(pausedMs) / 1000)
    if let current = Activity<TimerAttributes>.activities.first(where: {
      $0.attributes.sessionId == id && Self.isLive($0)
    }) {
      Self.enqueue { await current.update(ActivityContent(state: state, staleDate: nil)) }
      result("showing")
      return
    }
    guard ActivityAuthorizationInfo().areActivitiesEnabled else {
      result(FlutterError(code: "disabled", message: "Live Activities are off in Settings", details: nil))
      return
    }
    let attributes = TimerAttributes(
      sessionId: id, name: name, emoji: emoji, color: color,
      startedAt: Date(timeIntervalSince1970: Double(startMs) / 1000),
      previousSeconds: Double(previous), milestoneFrom: Double(from), milestoneTo: Double(to))
    do {
      _ = try Activity.request(
        attributes: attributes,
        content: ActivityContent(state: state, staleDate: nil),
        pushType: nil)
      result("showing")
    } catch {
      result(FlutterError(code: "request", message: "\(error)", details: nil))
    }
  }
}
