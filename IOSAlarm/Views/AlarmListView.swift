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
                    let backup = store.pendingBackup(of: alarm)
                    if let next = store.snoozeDate(of: alarm) ?? backup {
                        awakeRow(for: alarm, title: backup == nil ? "Snoozed" : "Are you awake?", next: next)
                    }
                }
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
        // While a sheet is open it shows the ringing screen itself; a covered view can't present.
        .ringingCover(isActive: editorTarget == nil && skipTarget == nil)
    }

    private func awakeRow(for alarm: Alarm, title: String, next: Date) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text("\(alarm.displayLabel) rings again at \(next.formatted(date: .omitted, time: .shortened))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Button("I’m Awake") { store.confirmAwake(alarm.id) }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(.black)
        }
        .padding(.vertical, 8)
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
