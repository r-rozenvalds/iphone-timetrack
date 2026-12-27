import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct LiveActivityBundle: WidgetBundle {
  var body: some Widget {
    TimerLiveActivity()
  }
}

struct TimerLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: TimerAttributes.self) { context in
      LockScreenView(attributes: context.attributes, endedAt: context.state.endedAt)
        .activityBackgroundTint(Color(red: 0.05, green: 0.05, blue: 0.08))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      let attributes = context.attributes
      let endedAt = context.state.endedAt
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Text(attributes.emoji).font(.system(size: 34)).padding(.leading, 4)
        }
        DynamicIslandExpandedRegion(.trailing) {
          StopButton(attributes: attributes, endedAt: endedAt)
        }
        DynamicIslandExpandedRegion(.center) {
          VStack(spacing: 0) {
            Text(attributes.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Elapsed(attributes: attributes, endedAt: endedAt)
              .font(.system(size: 34, weight: .bold, design: .rounded))
              .foregroundStyle(attributes.tint)
              .multilineTextAlignment(.center)
          }
        }
        DynamicIslandExpandedRegion(.bottom) {
          Milestone(attributes: attributes, endedAt: endedAt)
        }
      } compactLeading: {
        Text(attributes.emoji)
      } compactTrailing: {
        Elapsed(attributes: attributes, endedAt: endedAt)
          .font(.system(size: 14, weight: .semibold, design: .rounded))
          .foregroundStyle(attributes.tint)
          .multilineTextAlignment(.trailing)
          .frame(width: 58)
      } minimal: {
        Text(attributes.emoji)
      }
      .keylineTint(attributes.tint)
    }
  }
}

struct LockScreenView: View {
  let attributes: TimerAttributes
  let endedAt: Date?

  var body: some View {
    VStack(spacing: 10) {
      HStack(spacing: 12) {
        Text(attributes.emoji).font(.system(size: 38))
        VStack(alignment: .leading, spacing: 0) {
          Text(attributes.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
          Elapsed(attributes: attributes, endedAt: endedAt)
            .font(.system(size: 40, weight: .bold, design: .rounded))
            .foregroundStyle(attributes.tint)
        }
        Spacer(minLength: 0)
        StopButton(attributes: attributes, endedAt: endedAt)
      }
      Milestone(attributes: attributes, endedAt: endedAt)
    }
    .padding(16)
  }
}

/// iOS draws the ticking text itself; the app does not run for this.
struct Elapsed: View {
  let attributes: TimerAttributes
  let endedAt: Date?

  var body: some View {
    Group {
      if let endedAt {
        Text(Duration.seconds(max(0, endedAt.timeIntervalSince(attributes.startedAt))), format: .time(pattern: .hourMinuteSecond))
      } else {
        Text(timerInterval: attributes.startedAt...attributes.startedAt.addingTimeInterval(99 * 3600), countsDown: false)
      }
    }
    .monospacedDigit()
    .lineLimit(1)
    .minimumScaleFactor(0.6)
  }
}

struct StopButton: View {
  let attributes: TimerAttributes
  let endedAt: Date?

  var body: some View {
    if endedAt == nil {
      Button(intent: StopTimerIntent(sessionId: attributes.sessionId)) {
        Image(systemName: "stop.fill")
          .font(.system(size: 18, weight: .bold))
          .foregroundStyle(.black)
          .frame(width: 46, height: 46)
          .background(attributes.tint, in: Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Stop")
    } else {
      Image(systemName: "checkmark.circle.fill")
        .font(.system(size: 36))
        .foregroundStyle(attributes.tint)
        .accessibilityLabel("Stopped")
    }
  }
}

/// Lifetime hours and a bar towards the next milestone. The bar fills by itself while the timer runs.
struct Milestone: View {
  let attributes: TimerAttributes
  let endedAt: Date?

  private var total: Double {
    attributes.previousSeconds + max(0, (endedAt ?? attributes.startedAt).timeIntervalSince(attributes.startedAt))
  }

  var body: some View {
    VStack(spacing: 4) {
      bar.tint(attributes.tint)
      HStack {
        Text(endedAt == nil ? "\(hours(total)) before this session" : "\(hours(total)) in total")
        Spacer()
        Text("Next: \(Int(attributes.milestoneTo / 3600))h")
      }
      .font(.caption2)
      .foregroundStyle(.white.opacity(0.6))
    }
  }

  @ViewBuilder private var bar: some View {
    if endedAt == nil {
      let from = attributes.startedAt.addingTimeInterval(attributes.milestoneFrom - attributes.previousSeconds)
      let to = attributes.startedAt.addingTimeInterval(attributes.milestoneTo - attributes.previousSeconds)
      ProgressView(timerInterval: from...max(from, to), countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
    } else {
      let span = max(1, attributes.milestoneTo - attributes.milestoneFrom)
      ProgressView(value: min(1, max(0, (total - attributes.milestoneFrom) / span)))
    }
  }

  private func hours(_ seconds: Double) -> String {
    let minutes = Int(seconds / 60)
    return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
  }
}

extension TimerAttributes {
  var tint: Color {
    Color(
      red: Double((color >> 16) & 0xFF) / 255,
      green: Double((color >> 8) & 0xFF) / 255,
      blue: Double(color & 0xFF) / 255)
  }
}
