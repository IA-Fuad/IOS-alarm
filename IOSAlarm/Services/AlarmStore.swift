import Foundation
import Observation

/// Owns the alarms, persists them and keeps notifications in sync.
@MainActor
@Observable
final class AlarmStore {
    /// Shared with `SnoozeAlarmIntent`, which the system runs in the app's process.
    static let shared = AlarmStore()

    private(set) var alarms: [Alarm] = []
    /// The alarm currently ringing while the app is open.
    private(set) var ringingAlarm: Alarm?
    /// The moment skip counts are computed against; refreshed whenever the app becomes active.
    private(set) var now = Date()

    private let calculator = AlarmScheduleCalculator()
    private let scheduler: AlarmScheduler
    private let fileURL: URL
    @ObservationIgnored private var rescheduleTask: Task<Void, Never>?

    init(scheduler: AlarmScheduler? = nil, fileURL: URL? = nil) {
        self.scheduler = scheduler ?? .shared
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
        endRinging(&alarm)
        alarms.append(alarm)
        commit()
    }

    /// Saving from the editor turns the alarm on, like the Clock app.
    func update(_ alarm: Alarm, skipping count: Int) {
        guard let index = alarms.firstIndex(where: { $0.id == alarm.id }) else { return }
        var alarm = alarm
        alarm.isEnabled = true
        applySkip(count, to: &alarm)
        scheduler.stopRinging(alarm.id)
        endRinging(&alarm)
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
        scheduler.stopRinging(id)
        mutate(id) { alarm in
            alarm.isEnabled = enabled
            applySkip(0, to: &alarm)
            endRinging(&alarm)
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

    // MARK: - Backup ring

    /// When a snoozed alarm rings again.
    func snoozeDate(of alarm: Alarm) -> Date? {
        alarm.snoozedUntil.flatMap { $0 > now ? $0 : nil }
    }

    /// When the backup rings for an alarm that has already gone off, if the user hasn't confirmed yet.
    func pendingBackup(of alarm: Alarm) -> Date? {
        calculator.pendingBackup(of: alarm, now: now)
    }

    /// The user is up: cancels the snooze and the coming backup ring.
    func confirmAwake(_ id: UUID) {
        scheduler.stopRinging(id)
        mutate(id) { endRinging(&$0) }
    }

    private func endRinging(_ alarm: inout Alarm) {
        alarm.snoozedUntil = nil
        alarm.backupDate = nil
        alarm.backupHandledThrough = Date()
    }

    // MARK: - Housekeeping

    /// Ends finished skips, turns off one-time alarms that already rang and reschedules notifications.
    func refresh() {
        now = Date()
        let snoozedIDs = scheduler.snoozedAlarmIDs
        var changed = false
        for index in alarms.indices {
            var alarm = alarms[index]
            if let resume = alarm.resumeDate, resume <= now {
                alarm.resumeDate = nil // skip is over: continue as scheduled
            }
            if alarm.isEnabled && !alarm.isRepeating {
                if let armed = alarm.armedFireDate {
                    if armed <= now {
                        if alarm.backupRingEnabled, calculator.needsBackup(alarm, at: armed) {
                            alarm.backupDate = armed.addingTimeInterval(Alarm.backupDelay)
                            alarm.backupHandledThrough = armed
                        }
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
            if let date = alarm.snoozedUntil, date <= now { alarm.snoozedUntil = nil }
            if alarm.snoozedUntil == nil, snoozedIDs.contains(alarm.id) { startSnooze(&alarm) }
            if let date = alarm.backupDate, date <= now { alarm.backupDate = nil }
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

    func alarmDidFire(alarmID: String?, isBackup: Bool) {
        guard let alarmID, let uuid = UUID(uuidString: alarmID), var alarm = self.alarm(withID: uuid) else { return }
        if isBackup { alarm.snoozeEnabled = false }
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
            snooze(alarm.id)
        }
        stopRinging()
    }

    private func snooze(_ id: UUID) {
        scheduler.stopRinging(id)
        mutate(id) { startSnooze(&$0) }
    }

    /// Rings again in nine minutes, and moves the backup ring to after that.
    private func startSnooze(_ alarm: inout Alarm) {
        let date = Date().addingTimeInterval(Alarm.snoozeInterval)
        endRinging(&alarm)
        alarm.snoozedUntil = date
        alarm.backupDate = alarm.backupRingEnabled ? date.addingTimeInterval(Alarm.backupDelay) : nil
    }

    /// Picks up a snooze made on a system alarm and returns once the backup ring has been moved.
    func refreshAndWait() async {
        refresh()
        await rescheduleTask?.value
    }

    /// Returns once the snooze is scheduled and the notifications are up to date, because iOS may
    /// suspend the app as soon as the caller reports the action as handled.
    func handleNotificationAction(_ action: String, alarmID: String?) async {
        if action == NotificationScheduler.snoozeAction,
           let alarmID, let uuid = UUID(uuidString: alarmID) {
            snooze(uuid)
        } else {
            refresh()
        }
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
