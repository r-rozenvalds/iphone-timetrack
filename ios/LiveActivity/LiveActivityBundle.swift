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
      LockScreenView(attributes: context.attributes, state: context.state)
        .activityBackgroundTint(Color(red: 0.05, green: 0.05, blue: 0.08))
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      let attributes = context.attributes
      let state = context.state
      return DynamicIsland {
        // Beside the camera there is only room for short text. Everything else goes below it, away from the
        // rounded corners, which clip whatever comes too close.
        DynamicIslandExpandedRegion(.leading) {
          HStack(spacing: 6) {
            Text(attributes.emoji)
            Text(attributes.name).fontWeight(.semibold)
          }
          .font(.subheadline)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
          .padding(.leading, 10)
          .padding(.top, 4)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text(state.caption ?? "Next: \(Int(attributes.milestoneTo / 3600))h")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.trailing, 10)
            .padding(.top, 4)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(spacing: 10) {
            HStack(spacing: 10) {
              Elapsed(attributes: attributes, state: state)
                .font(.system(size: 36, weight: .bold, design: .rounded))
                .foregroundStyle(attributes.tint)
              Spacer(minLength: 0)
              Controls(attributes: attributes, state: state, size: 42)
            }
            MilestoneBar(attributes: attributes, state: state)
          }
          .padding(.horizontal, 12)
          .padding(.top, 2)
          .padding(.bottom, 10)
        }
      } compactLeading: {
        Text(attributes.emoji)
      } compactTrailing: {
        Elapsed(attributes: attributes, state: state)
          .font(.system(size: 14, weight: .semibold, design: .rounded))
          .foregroundStyle(attributes.tint)
          .multilineTextAlignment(.trailing)
          .frame(width: 58)
      } minimal: {
        if state.pausedAt != nil {
          Image(systemName: "pause.fill").foregroundStyle(attributes.tint)
        } else {
          Text(attributes.emoji)
        }
      }
      .keylineTint(attributes.tint)
    }
  }
}

struct LockScreenView: View {
  let attributes: TimerAttributes
  let state: TimerAttributes.ContentState

  var body: some View {
    VStack(spacing: 10) {
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 0) {
          Text("\(attributes.emoji) \(attributes.name)" + (state.caption.map { " · \($0)" } ?? ""))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white.opacity(0.7))
            .lineLimit(1)
          Elapsed(attributes: attributes, state: state)
            .font(.system(size: 40, weight: .bold, design: .rounded))
            .foregroundStyle(attributes.tint)
        }
        Spacer(minLength: 0)
        Controls(attributes: attributes, state: state, size: 46)
      }
      VStack(spacing: 4) {
        MilestoneBar(attributes: attributes, state: state)
        HStack {
          Text(lifetime)
          Spacer()
          Text("Next: \(Int(attributes.milestoneTo / 3600))h")
        }
        .font(.caption2)
        .foregroundStyle(.white.opacity(0.6))
      }
    }
    .padding(16)
  }

  private var lifetime: String {
    if let frozen = attributes.frozenSeconds(state) {
      return "\(hours(attributes.previousSeconds + frozen)) in total"
    }
    return "\(hours(attributes.previousSeconds)) before this session"
  }

  private func hours(_ seconds: Double) -> String {
    let minutes = Int(seconds / 60)
    return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
  }
}

/// iOS draws the ticking text itself; the app does not run for this.
struct Elapsed: View {
  let attributes: TimerAttributes
  let state: TimerAttributes.ContentState

  var body: some View {
    let start = attributes.effectiveStart(state)
    Group {
      if let frozen = attributes.frozenSeconds(state) {
        // The same style as the ticking text, which leaves out the hours until there is one.
        Text(Duration.seconds(frozen), format: .time(pattern: frozen < 3600 ? .minuteSecond : .hourMinuteSecond))
          .opacity(state.pausedAt == nil ? 1 : 0.55)
      } else {
        Text(timerInterval: start...start.addingTimeInterval(99 * 3600), countsDown: false)
      }
    }
    .monospacedDigit()
    .lineLimit(1)
    .minimumScaleFactor(0.6)
  }
}

struct Controls: View {
  let attributes: TimerAttributes
  let state: TimerAttributes.ContentState
  let size: CGFloat

  var body: some View {
    if state.endedAt == nil {
      let paused = state.pausedAt != nil
      Button(intent: PauseTimerIntent(sessionId: attributes.sessionId, pause: !paused)) {
        icon(paused ? "play.fill" : "pause.fill", foreground: .black, background: attributes.tint)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(paused ? "Continue" : "Pause")
      Button(intent: StopTimerIntent(sessionId: attributes.sessionId)) {
        icon("stop.fill", foreground: .white, background: .white.opacity(0.2))
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Stop")
    } else {
      Image(systemName: "checkmark.circle.fill")
        .font(.system(size: size * 0.8))
        .foregroundStyle(attributes.tint)
        .accessibilityLabel("Stopped")
    }
  }

  private func icon(_ name: String, foreground: Color, background: Color) -> some View {
    Image(systemName: name)
      .font(.system(size: size * 0.4, weight: .bold))
      .foregroundStyle(foreground)
      .frame(width: size, height: size)
      .background(background, in: Circle())
  }
}

/// Progress towards the next milestone. It fills by itself while the timer runs.
struct MilestoneBar: View {
  let attributes: TimerAttributes
  let state: TimerAttributes.ContentState

  var body: some View {
    bar.tint(attributes.tint)
  }

  @ViewBuilder private var bar: some View {
    if let frozen = attributes.frozenSeconds(state) {
      let span = max(1, attributes.milestoneTo - attributes.milestoneFrom)
      ProgressView(value: min(1, max(0, (attributes.previousSeconds + frozen - attributes.milestoneFrom) / span)))
    } else {
      let zero = attributes.effectiveStart(state).addingTimeInterval(-attributes.previousSeconds)
      let from = zero.addingTimeInterval(attributes.milestoneFrom)
      let to = zero.addingTimeInterval(max(attributes.milestoneFrom, attributes.milestoneTo))
      ProgressView(timerInterval: from...to, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
    }
  }
}

extension TimerAttributes.ContentState {
  var caption: String? {
    if endedAt != nil { return "Saved" }
    return pausedAt == nil ? nil : "Paused"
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
