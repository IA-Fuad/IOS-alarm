import ActivityKit
import AlarmKit
import AppIntents
import CryptoKit
import SwiftUI

/// Keeps the system's alarms in sync with the planner's rings.
@available(iOS 26.0, *)
@MainActor
final class AlarmKitScheduler {
    static let shared = AlarmKitScheduler()

    /// A ring as AlarmKit sees it. The weekly rings of one alarm share a single system alarm.
    private struct Ring {
        var id: UUID
        var alarm: Alarm
        var kind: PlannedNotification.Kind
        var schedule: AlarmKit.Alarm.Schedule

        /// Changes whenever the system alarm has to be replaced.
        var signature: String {
            "\(schedule)|\(alarm.displayLabel)|\(alarm.soundID)|\(alarm.snoozeEnabled)"
        }
    }

    /// What was scheduled under each system alarm ID; AlarmKit doesn't hand the details back.
    private struct Record: Codable {
        var alarmID: UUID
        var signature: String
    }

    private let manager = AlarmManager.shared
    private let planner = NotificationPlanner()
    private static let recordsKey = "alarmKitRecords"

    private var records: [String: Record] {
        get {
            UserDefaults.standard.data(forKey: Self.recordsKey)
                .flatMap { try? JSONDecoder().decode([String: Record].self, from: $0) } ?? [:]
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: Self.recordsKey) }
    }

    var isAuthorized: Bool { manager.authorizationState == .authorized }

    func requestAuthorization() async -> Bool {
        (try? await manager.requestAuthorization()) == .authorized
    }

    func observeChanges(_ onChange: () -> Void) async {
        for await _ in manager.alarmUpdates { onChange() }
    }

    func cancelAll() {
        for existing in (try? manager.alarms) ?? [] { try? manager.cancel(id: existing.id) }
        records = [:]
    }

    /// Alarms the user has snoozed; the system counts down and rings them again by itself.
    var snoozedAlarmIDs: Set<UUID> {
        let snoozed = ((try? manager.alarms) ?? []).filter { $0.state == .countdown }
        return Set(snoozed.compactMap { records[$0.id.uuidString]?.alarmID })
    }

    /// Stops this alarm if it is ringing or snoozed.
    func stopRinging(_ alarmID: UUID) {
        for existing in (try? manager.alarms) ?? []
        where isActive(existing) && records[existing.id.uuidString]?.alarmID == alarmID {
            try? manager.stop(id: existing.id)
        }
    }

    private func isActive(_ alarm: AlarmKit.Alarm) -> Bool {
        alarm.state == .alerting || alarm.state == .countdown
    }

    /// Changes only what differs from the plan, and leaves an alarm that is ringing or snoozed alone.
    func reschedule(alarms: [Alarm], now: Date = Date()) async {
        guard let existing = try? manager.alarms else { return }
        let rings = rings(for: alarms, now: now)
        let wanted = Dictionary(uniqueKeysWithValues: rings.map { ($0.id, $0.signature) })
        let alarmIDs = Set(alarms.map(\.id))
        var records = records
        var kept: Set<UUID> = []

        for system in existing {
            let record = records[system.id.uuidString]
            let isInUse = isActive(system) && record.map { alarmIDs.contains($0.alarmID) } ?? false
            if isInUse || (record != nil && record?.signature == wanted[system.id]) {
                kept.insert(system.id)
            } else {
                try? manager.cancel(id: system.id)
            }
        }
        records = records.filter { id, _ in kept.contains { $0.uuidString == id } }

        // Soonest first, so that if the system's limit is reached the far-off ones are left out.
        for ring in rings where !kept.contains(ring.id) {
            records[ring.id.uuidString] = Record(alarmID: ring.alarm.id, signature: ring.signature)
            self.records = records
            do {
                _ = try await manager.schedule(id: ring.id, configuration: configuration(for: ring))
            } catch {
                records[ring.id.uuidString] = nil
            }
        }
        self.records = records
    }

    private func rings(for alarms: [Alarm], now: Date) -> [Ring] {
        let alarmsByID = Dictionary(uniqueKeysWithValues: alarms.map { ($0.id, $0) })
        // The system rings a snoozed alarm again by itself.
        let plans = planner.plan(for: alarms, now: now).filter { $0.kind != .snooze }
        var weekdays: [String: [Weekday]] = [:]
        for plan in plans {
            if case let .weekly(day, _, _) = plan.trigger { weekdays[Self.weeklyKey(plan), default: []].append(day) }
        }

        var seen: Set<UUID> = []
        return plans.compactMap { plan in
            guard let alarm = alarmsByID[plan.alarmID] else { return nil }
            let key: String
            let schedule: AlarmKit.Alarm.Schedule
            switch plan.trigger {
            case let .once(date):
                key = plan.identifier
                schedule = .fixed(date)
            case let .weekly(_, hour, minute):
                key = Self.weeklyKey(plan)
                let days = weekdays[key, default: []].sorted().map(\.localeWeekday)
                schedule = .relative(.init(time: .init(hour: hour, minute: minute), repeats: .weekly(days)))
            }
            let id = Self.uuid(for: key)
            guard seen.insert(id).inserted else { return nil }
            return Ring(id: id, alarm: alarm, kind: plan.kind, schedule: schedule)
        }
    }

    private static func weeklyKey(_ plan: PlannedNotification) -> String {
        "\(plan.alarmID.uuidString)-\(plan.kind.rawValue)-weekly"
    }

    /// AlarmKit identifies alarms by UUID; derive a stable one from the planner's identifier.
    private static func uuid(for key: String) -> UUID {
        let bytes = Array(SHA256.hash(data: Data(key.utf8)))
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    private func configuration(for ring: Ring) -> AlarmManager.AlarmConfiguration<RingMetadata> {
        let alarm = ring.alarm
        let title: LocalizedStringResource = ring.kind == .backup
            ? "\(alarm.displayLabel) (backup ring)" : "\(alarm.displayLabel)"
        let canSnooze = alarm.snoozeEnabled && ring.kind != .backup
        let snooze = canSnooze ? AlarmButton(text: "Snooze", textColor: .black, systemImageName: "zzz") : nil

        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = .init(title: title, secondaryButton: snooze, secondaryButtonBehavior: canSnooze ? .countdown : nil)
        } else {
            alert = .init(title: title,
                          stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill"),
                          secondaryButton: snooze, secondaryButtonBehavior: canSnooze ? .countdown : nil)
        }
        let countdown = canSnooze ? AlarmPresentation.Countdown(title: title) : nil
        return .init(countdownDuration: canSnooze ? .init(preAlert: nil, postAlert: Alarm.snoozeInterval) : nil,
                     schedule: ring.schedule,
                     attributes: AlarmAttributes(presentation: .init(alert: alert, countdown: countdown),
                                                 metadata: RingMetadata(), tintColor: .orange),
                     secondaryIntent: canSnooze ? SnoozeAlarmIntent() : nil,
                     sound: .named(alarm.sound.fileName ?? "silence.wav"))
    }
}

/// Runs when Snooze is tapped on a system alarm. The system does the snoozing; this only wakes the
/// app in the background, so that it moves the backup ring to after the snooze.
struct SnoozeAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Snooze Alarm"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await AlarmStore.shared.refreshAndWait()
        return .result()
    }
}

private extension Weekday {
    var localeWeekday: Locale.Weekday {
        switch self {
        case .sunday: .sunday
        case .monday: .monday
        case .tuesday: .tuesday
        case .wednesday: .wednesday
        case .thursday: .thursday
        case .friday: .friday
        case .saturday: .saturday
        }
    }
}
