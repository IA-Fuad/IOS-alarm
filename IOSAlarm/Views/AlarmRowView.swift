import SwiftUI

struct AlarmRowView: View {
    let alarm: Alarm
    let skippedCount: Int
    let isEditing: Bool
    let onToggle: (Bool) -> Void

    private var isActive: Bool { alarm.isEnabled && skippedCount == 0 }

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                timeText
                Text(subtitle)
                    .font(.subheadline)
                if skippedCount > 0, let resume = alarm.resumeDate {
                    // Not a Label: inside a List it reserves a wide icon column and indents the separators.
                    HStack(spacing: 4) {
                        Image(systemName: "forward.end.fill")
                        Text(skipText(resume: resume))
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.orange)
                    .padding(.top, 4)
                }
            }
            .foregroundStyle(isActive ? .primary : .secondary)

            Spacer(minLength: 12)

            if isEditing {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            } else {
                Toggle("Enabled", isOn: Binding(get: { alarm.isEnabled }, set: onToggle))
                    .labelsHidden()
                    .tint(.green)
            }
        }
        .padding(.vertical, 2)
    }

    private var timeText: some View {
        let parts = TimeFormatting.parts(hour: alarm.hour, minute: alarm.minute)
        return HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(parts.time)
                .font(.system(size: 54, weight: .light))
            if let period = parts.period {
                Text(period)
                    .font(.system(size: 30, weight: .light))
            }
        }
    }

    private var subtitle: String {
        [alarm.displayLabel, alarm.repeatDays.rowSummary()]
            .compactMap { $0 }
            .joined(separator: ", ")
    }

    private func skipText(resume: Date) -> String {
        let day = resume.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        let what = skippedCount == 1 ? "Skipping next alarm" : "Skipping next \(skippedCount) alarms"
        return "\(what) · resumes \(day)"
    }
}
