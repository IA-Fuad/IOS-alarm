import SwiftUI

/// The main "Alarms" screen, modelled on the Clock app.
struct AlarmListView: View {
    @Environment(AlarmStore.self) private var store
    @State private var editorTarget: EditorTarget?
    @State private var skipTarget: Alarm?
    @State private var isEditing = false

    enum EditorTarget: Identifiable {
        case new
        case existing(Alarm)

        var id: String {
            switch self {
            case .new: "new"
            case .existing(let alarm): alarm.id.uuidString
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.sortedAlarms) { alarm in
                    row(for: alarm)
                }
                .onDelete { store.delete(atSortedOffsets: $0) }
            }
            .listStyle(.plain)
            .overlay {
                if store.alarms.isEmpty {
                    Text("No Alarms")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
            .environment(\.editMode, .constant(isEditing ? .active : .inactive))
            .animation(.default, value: isEditing)
            .navigationTitle("Alarms")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !store.alarms.isEmpty || isEditing {
                        Button(isEditing ? "Done" : "Edit") { isEditing.toggle() }
                            .fontWeight(isEditing ? .semibold : .regular)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editorTarget = .new
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add Alarm")
                }
            }
        }
        .tint(.orange)
        .onChange(of: store.alarms.isEmpty) { _, isEmpty in
            if isEmpty { isEditing = false }
        }
        .sheet(item: $editorTarget) { target in
            switch target {
            case .new:
                AlarmEditView(alarm: nil, initialSkipCount: 0)
            case .existing(let alarm):
                AlarmEditView(alarm: alarm, initialSkipCount: store.skippedOccurrences(of: alarm).count)
            }
        }
        .sheet(item: $skipTarget) { alarm in
            SkipAlarmSheet(alarm: alarm, initialCount: max(1, store.skippedOccurrences(of: alarm).count))
                .presentationDetents([.medium, .large])
        }
        .fullScreenCover(item: Binding(get: { store.ringingAlarm },
                                       set: { if $0 == nil { store.stopRinging() } })) { alarm in
            RingingView(alarm: alarm,
                        onSnooze: { store.snoozeRinging() },
                        onStop: { store.stopRinging() })
        }
    }

    @ViewBuilder
    private func row(for alarm: Alarm) -> some View {
        let skipped = store.skippedOccurrences(of: alarm)
        AlarmRowView(alarm: alarm,
                     skippedCount: skipped.count,
                     isEditing: isEditing,
                     onToggle: { store.setEnabled($0, for: alarm.id) })
            .contentShape(Rectangle())
            .onTapGesture { editorTarget = .existing(alarm) }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(role: .destructive) {
                    store.delete(id: alarm.id)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .tint(.red)
                if skipped.isEmpty {
                    Button {
                        store.skip(1, for: alarm.id)
                    } label: {
                        Label("Skip Next", systemImage: "forward.end.fill")
                    }
                    .tint(.orange)
                } else {
                    Button {
                        store.resume(alarm.id)
                    } label: {
                        Label("Resume", systemImage: "arrow.uturn.backward")
                    }
                    .tint(.blue)
                }
            }
            .contextMenu {
                Button {
                    store.skip(1, for: alarm.id)
                } label: {
                    Label("Skip Next Alarm", systemImage: "forward.end")
                }
                Button {
                    skipTarget = alarm
                } label: {
                    Label("Skip Multiple…", systemImage: "forward.end.alt")
                }
                if !skipped.isEmpty {
                    Button {
                        store.resume(alarm.id)
                    } label: {
                        Label("Resume Now", systemImage: "arrow.uturn.backward")
                    }
                }
                Divider()
                Button(role: .destructive) {
                    store.delete(id: alarm.id)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .tint(.red)
            }
    }
}

#Preview {
    AlarmListView()
        .environment(AlarmStore())
}
