import SwiftUI

struct RepeatPickerView: View {
    @Binding var selection: Set<Weekday>

    var body: some View {
        List {
            ForEach(Weekday.ordered()) { day in
                Button {
                    if selection.contains(day) {
                        selection.remove(day)
                    } else {
                        selection.insert(day)
                    }
                } label: {
                    HStack {
                        Text("Every \(day.fullName())")
                            .foregroundStyle(Color.primary)
                        Spacer()
                        if selection.contains(day) {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                                .foregroundStyle(.tint)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Repeat")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct LabelEditView: View {
    @Binding var label: String
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        List {
            TextField("Alarm", text: $label)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit { dismiss() }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Label")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { focused = true }
    }
}

struct SoundPickerView: View {
    @Binding var selection: String

    var body: some View {
        List {
            Section("Ringtones") {
                ForEach(AlarmSound.all) { sound in
                    Button {
                        selection = sound.id
                        AlarmPlayer.shared.play(sound, loop: false)
                    } label: {
                        HStack {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                                .foregroundStyle(.tint)
                                .opacity(selection == sound.id ? 1 : 0)
                            Text(sound.name)
                                .foregroundStyle(Color.primary)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Sound")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { AlarmPlayer.shared.stop() }
    }
}

/// Lets the user pick how many upcoming alarms to silence (defaults to 1).
struct SkipAlarmSheet: View {
    @Environment(AlarmStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let alarm: Alarm
    @State private var count: Int

    init(alarm: Alarm, initialCount: Int = 1) {
        self.alarm = alarm
        _count = State(initialValue: initialCount)
    }

    var body: some View {
        let preview = store.skipPreview(for: alarm, count: count)
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $count, in: 1...99) {
                        LabeledContent("Skip Next", value: count == 1 ? "1 alarm" : "\(count) alarms")
                    }
                } footer: {
                    Text("The alarm stays on and turns back on by itself after the skipped alarms.")
                }

                Section("Silenced") {
                    ForEach(preview.skipped.prefix(20), id: \.self) { date in
                        Text(date.formatted(date: .complete, time: .shortened))
                            .strikethrough()
                            .foregroundStyle(.secondary)
                    }
                    if preview.skipped.count > 20 {
                        Text("and \(preview.skipped.count - 20) more…")
                            .foregroundStyle(.secondary)
                    }
                }

                if let resume = preview.resume {
                    Section("Rings Again") {
                        Text(resume.formatted(date: .complete, time: .shortened))
                    }
                }
            }
            .navigationTitle("Skip \(alarm.displayLabel)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Skip") {
                        store.skip(count, for: alarm.id)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .tint(.orange)
        .ringingCover()
    }
}

/// Full-screen view shown when an alarm goes off while the app is open.
struct RingingView: View {
    let alarm: Alarm
    let onSnooze: () -> Void
    let onStop: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 16) {
                Spacer()
                Text(alarm.displayLabel)
                    .font(.title2)
                    .foregroundStyle(.white.opacity(0.7))
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(context.date.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 84, weight: .thin))
                        .monospacedDigit()
                }
                Spacer()
                if alarm.snoozeEnabled {
                    Button(action: onSnooze) {
                        Text("Snooze")
                            .font(.title2.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                            .background(Color.orange, in: Capsule())
                            .foregroundStyle(.black)
                    }
                }
                Button(action: onStop) {
                    Text("Stop")
                        .font(.title2.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(Color.white.opacity(0.2), in: Capsule())
                }
            }
            .foregroundStyle(.white)
            .padding(32)
        }
    }
}

/// Shows the ringing screen over this view. Every sheet needs its own, because a view that is
/// already presenting a sheet can't present the ringing screen on top of it.
private struct RingingCover: ViewModifier {
    @Environment(AlarmStore.self) private var store
    let isActive: Bool

    func body(content: Content) -> some View {
        content.fullScreenCover(item: Binding(get: { isActive ? store.ringingAlarm : nil },
                                              set: { if $0 == nil { store.stopRinging() } })) { alarm in
            RingingView(alarm: alarm,
                        onSnooze: { store.snoozeRinging() },
                        onStop: { store.stopRinging() })
        }
    }
}

extension View {
    func ringingCover(isActive: Bool = true) -> some View {
        modifier(RingingCover(isActive: isActive))
    }
}
