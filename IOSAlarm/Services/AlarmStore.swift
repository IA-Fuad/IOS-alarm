import Foundation
import Observation

/// Owns the alarms, persists them and keeps notifications in sync.
@MainActor
@Observable
final class AlarmStore {
    private(set) var alarms: [Alarm] = []
    /// The alarm currently ringing while the app is open.
    private(set) var ringingAlarm: Alarm?
    /// The moment skip counts are computed against; refreshed whenever the app becomes active.
    private(set) var now = Date()

    private let calculator = AlarmScheduleCalculator()
    private let scheduler: NotificationScheduler
    private let fileURL: URL
    @ObservationIgnored private var rescheduleTask: Task<Void, Never>?

    init(scheduler: NotificationScheduler = .shared, fileURL: URL? = nil) {
        self.scheduler = scheduler
        self.fileURL = fileURL ?? Self.defaultFileURL
        load()
    }

    var sortedAlarms: [Alarm] {
        alarms.sorted { ($0.hour, $0.minute) < ($1.hour, $1.minute) }
    }

    func alarm(withID id: UUID) -> Alarm? {
        alarms.first { $0.id == id }
    }

    // MARK: - Editing

    func add(_ alarm: Alarm, skipping count: Int = 0) {
        var alarm = alarm
        alarm.isEnabled = true
        applySkip(count, to: &alarm)
        alarms.append(alarm)
        commit()
    }

    /// Saving from the editor turns the alarm on, like the Clock app.
    func update(_ alarm: Alarm, skipping count: Int) {
        guard let index = alarms.firstIndex(where: { $0.id == alarm.id }) else { return }
        var alarm = alarm
        alarm.isEnabled = true
        applySkip(count, to: &alarm)
        alarms[index] = alarm
        commit()
    }

    func delete(id: UUID) {
        alarms.removeAll { $0.id == id }
        commit()
    }

    func delete(atSortedOffsets offsets: IndexSet) {
        let ids = offsets.map { sortedAlarms[$0].id }
        alarms.removeAll { ids.contains($0.id) }
        commit()
    }

    func setEnabled(_ enabled: Bool, for id: UUID) {
        mutate(id) { alarm in
            alarm.isEnabled = enabled
            applySkip(0, to: &alarm)
        }
        if !enabled {
            Task { await scheduler.cancelSnoozes(for: id) }
        }
    }

    // MARK: - Skipping

    /// Silences the next `count` scheduled times; the alarm then turns itself back on.
    func skip(_ count: Int, for id: UUID) {
        mutate(id) { alarm in
            alarm.isEnabled = true
            applySkip(count, to: &alarm)
        }
    }

    /// Cancels an active skip so the alarm rings at its next scheduled time.
    func resume(_ id: UUID) {
        mutate(id) { applySkip(0, to: &$0) }
    }

    func skippedOccurrences(of alarm: Alarm) -> [Date] {
        calculator.skippedOccurrences(of: alarm, now: now)
    }

    func skipPreview(for alarm: Alarm, count: Int) -> (skipped: [Date], resume: Date?) {
        calculator.skipPreview(for: alarm, skipping: count, after: Date())
    }

    private func applySkip(_ count: Int, to alarm: inout Alarm) {
        now = Date()
        alarm.resumeDate = alarm.isEnabled ? calculator.resumeDate(for: alarm, skipping: count, after: now) : nil
        alarm.armedFireDate = nil
        if alarm.isEnabled && !alarm.isRepeating {
            alarm.armedFireDate = alarm.resumeDate ?? calculator.occurrences(of: alarm, after: now, limit: 1).first
        }
    }

    // MARK: - Housekeeping

    /// Ends finished skips, turns off one-time alarms that already rang and reschedules notifications.
    func refresh() {
        now = Date()
        var changed = false
        for index in alarms.indices {
            var alarm = alarms[index]
            if let resume = alarm.resumeDate, resume <= now {
                alarm.resumeDate = nil // skip is over: continue as scheduled
            }
            if alarm.isEnabled && !alarm.isRepeating {
                if let armed = alarm.armedFireDate {
                    if armed <= now {
                        alarm.isEnabled = false
                        alarm.armedFireDate = nil
                    }
                } else {
                    alarm.armedFireDate = calculator.occurrences(of: alarm, after: now, limit: 1).first
                }
            }
            if !alarm.isEnabled {
                alarm.resumeDate = nil
            }
            if alarm != alarms[index] {
                alarms[index] = alarm
                changed = true
            }
        }
        if changed { save() }
        reschedule()
    }

    private func mutate(_ id: UUID, _ change: (inout Alarm) -> Void) {
        guard let index = alarms.firstIndex(where: { $0.id == id }) else { return }
        change(&alarms[index])
        commit()
    }

    private func commit() {
        save()
        refresh()
    }

    private func reschedule() {
        let snapshot = alarms
        let previous = rescheduleTask
        let scheduler = scheduler
        rescheduleTask = Task {
            await previous?.value
            await scheduler.reschedule(alarms: snapshot)
        }
    }

    // MARK: - Ringing

    func alarmDidFire(alarmID: String?) {
        guard let alarmID, let uuid = UUID(uuidString: alarmID), let alarm = self.alarm(withID: uuid) else { return }
        ringingAlarm = alarm
        AlarmPlayer.shared.play(alarm.sound, loop: true)
    }

    func stopRinging() {
        AlarmPlayer.shared.stop()
        ringingAlarm = nil
        refresh()
    }

    func snoozeRinging() {
        if let alarm = ringingAlarm {
            Task { await scheduler.scheduleSnooze(for: alarm) }
        }
        stopRinging()
    }

    /// Returns once the snooze is scheduled and the notifications are up to date, because iOS may
    /// suspend the app as soon as the caller reports the action as handled.
    func handleNotificationAction(_ action: String, alarmID: String?) async {
        if action == NotificationScheduler.snoozeAction,
           let alarmID, let uuid = UUID(uuidString: alarmID), let alarm = self.alarm(withID: uuid) {
            await scheduler.scheduleSnooze(for: alarm)
        }
        refresh()
        await rescheduleTask?.value
    }

    // MARK: - Persistence

    private static var defaultFileURL: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("alarms.json")
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Alarm].self, from: data) else { return }
        alarms = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(alarms) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
