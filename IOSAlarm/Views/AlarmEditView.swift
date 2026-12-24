import SwiftUI

/// The "Add Alarm" / "Edit Alarm" sheet.
struct AlarmEditView: View {
    @Environment(AlarmStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private let isNew: Bool
    @State private var draft: Alarm
    @State private var time: Date
    @State private var skipCount: Int

    init(alarm existing: Alarm?, initialSkipCount: Int) {
        let alarm = existing ?? Alarm.newDefault()
        isNew = existing == nil
        _draft = State(initialValue: alarm)
        _time = State(initialValue: alarm.timeDate())
        _skipCount = State(initialValue: initialSkipCount)
    }

    /// The draft with the time from the wheel applied.
    private var editedAlarm: Alarm {
        var alarm = draft
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        alarm.hour = parts.hour ?? alarm.hour
        alarm.minute = parts.minute ?? alarm.minute
        return alarm
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                }
                .listRowBackground(Color.clear)

                Section {
                    NavigationLink {
                        RepeatPickerView(selection: $draft.repeatDays)
                    } label: {
                        LabeledContent("Repeat", value: draft.repeatDays.summary())
                    }
                    NavigationLink {
                        LabelEditView(label: $draft.label)
                    } label: {
                        LabeledContent("Label", value: draft.displayLabel)
                    }
                    NavigationLink {
                        SoundPickerView(selection: $draft.soundID)
                    } label: {
                        LabeledContent("Sound", value: draft.sound.name)
                    }
                    Toggle("Snooze", isOn: $draft.snoozeEnabled)
                        .tint(.green)
                    Toggle("Backup Ring", isOn: $draft.backupRingEnabled)
                        .tint(.green)
                } footer: {
                    if draft.backupRingEnabled {
                        Text("Rings again 5 minutes later, however you stop the alarm, unless you open the app and tap I’m Awake.")
                    }
                }

                Section {
                    Stepper(value: $skipCount, in: 0...99) {
                        LabeledContent("Skip Next", value: skipValue)
                    }
                } footer: {
                    Text(skipFooter)
                }

                if !isNew {
                    Section {
                        Button("Delete Alarm", role: .destructive) {
                            store.delete(id: draft.id)
                            dismiss()
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(isNew ? "Add Alarm" : "Edit Alarm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                }
            }
        }
        .tint(.orange)
        .ringingCover()
    }

    private var skipValue: String {
        switch skipCount {
        case 0: "Off"
        case 1: "1 alarm"
        default: "\(skipCount) alarms"
        }
    }

    private var skipFooter: String {
        guard skipCount > 0 else {
            return "Silence the next few scheduled alarms without turning this alarm off. It turns back on by itself afterwards."
        }
        let preview = store.skipPreview(for: editedAlarm, count: skipCount)
        let format = Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day()
        var shown = preview.skipped.prefix(3).map { $0.formatted(format) }.joined(separator: ", ")
        if preview.skipped.count > 3 { shown += " and \(preview.skipped.count - 3) more" }
        guard let resume = preview.resume else { return "Silenced: \(shown)." }
        return "Silenced: \(shown). Rings again \(resume.formatted(format)) at "
            + TimeFormatting.string(hour: editedAlarm.hour, minute: editedAlarm.minute) + "."
    }

    private func save() {
        if isNew {
            store.add(editedAlarm, skipping: skipCount)
        } else {
            store.update(editedAlarm, skipping: skipCount)
        }
        dismiss()
    }
}
