import ActivityKit
import Flutter
import Foundation

/// Channel `timetrack/activity`: shows the running session on the lock screen and in the Dynamic Island.
final class LiveActivityPlugin: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "timetrack/activity", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(LiveActivityPlugin(), channel: channel)
    NotificationCenter.default.addObserver(
      forName: .timerStoppedFromActivity, object: nil, queue: .main
    ) { _ in
      channel.invokeMethod("stopped", arguments: nil)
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
      Self.end { _ in true }
      result(nil)
    case "pendingStop":
      result(Self.pendingStop())
    case "clearStop":
      guard let id = call.arguments as? Int else {
        result(FlutterError(code: "args", message: "session id missing", details: nil))
        return
      }
      PendingStop.clear(sessionId: id)
      Self.end { $0.attributes.sessionId == id }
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
      Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }
  }

  private static func pendingStop() -> [String: Any]? {
    if var stop = PendingStop.load() {
      stop["source"] = "app"
      return stop
    }
    for activity in Activity<TimerAttributes>.activities {
      if let ended = activity.content.state.endedAt {
        return [
          "sessionId": activity.attributes.sessionId,
          "endMs": PendingStop.milliseconds(ended),
          "source": "activity",
        ]
      }
    }
    return nil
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
      let to = args["milestoneTo"] as? Int
    else {
      result(FlutterError(code: "args", message: "bad arguments", details: nil))
      return
    }
    Self.end { !($0.attributes.sessionId == id && Self.isLive($0)) }
    if Activity<TimerAttributes>.activities.contains(where: { $0.attributes.sessionId == id && Self.isLive($0) }) {
      result("already showing")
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
        content: ActivityContent(state: TimerAttributes.ContentState(endedAt: nil), staleDate: nil),
        pushType: nil)
      result("showing")
    } catch {
      result(FlutterError(code: "request", message: "\(error)", details: nil))
    }
  }
}
