import ActivityKit
import AlarmKit
import SwiftUI
import WidgetKit

@main
struct AlarmWidgets: WidgetBundle {
    var body: some Widget { SnoozeWidget() }
}

/// The countdown shown on the Lock Screen and in the Dynamic Island while an alarm is snoozed.
/// AlarmKit needs this extension: without it, the system may drop alarms that can be snoozed.
struct SnoozeWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<RingMetadata>.self) { context in
            HStack {
                Label(context.attributes.presentation.countdown?.title ?? "Snoozed", systemImage: context.state.symbol)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                CountdownText(state: context.state)
                    .font(.system(size: 40, weight: .light))
            }
            .foregroundStyle(.orange)
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.attributes.presentation.countdown?.title ?? "Snoozed", systemImage: context.state.symbol)
                        .lineLimit(1)
                        .foregroundStyle(.orange)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CountdownText(state: context.state)
                        .font(.title)
                        .foregroundStyle(.orange)
                }
            } compactLeading: {
                Image(systemName: context.state.symbol).foregroundStyle(.orange)
            } compactTrailing: {
                CountdownText(state: context.state)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: 44)
            } minimal: {
                Image(systemName: context.state.symbol).foregroundStyle(.orange)
            }
        }
    }
}

private extension AlarmPresentationState {
    /// The card can also appear while the alarm is ringing, for example after the side button is pressed.
    var symbol: String {
        if case .countdown = mode { "zzz" } else { "alarm.fill" }
    }
}

private struct CountdownText: View {
    let state: AlarmPresentationState

    var body: some View {
        if case let .countdown(countdown) = state.mode {
            Text(timerInterval: Date.now...max(.now, countdown.fireDate), countsDown: true)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }
}
