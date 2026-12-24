import Foundation
import UserNotifications

/// Keeps the system's pending local notifications in sync with the alarms.
/// Used before iOS 26 and when the user has not allowed system alarms (see `AlarmScheduler`).
final class NotificationScheduler {
    static let shared = NotificationScheduler()

    static let alarmCategory = "ALARM"
    static let alarmWithSnoozeCategory = "ALARM_SNOOZE"
    static let snoozeAction = "SNOOZE"
    static let stopAction = "STOP"
    static let alarmIDKey = "alarmID"
    static let isBackupKey = "isBackup"

    private let center = UNUserNotificationCenter.current()
    var planner = NotificationPlanner()

    func registerCategories() {
        let snooze = UNNotificationAction(identifier: Self.snoozeAction, title: "Snooze", options: [])
        let stop = UNNotificationAction(identifier: Self.stopAction, title: "Stop", options: [.destructive])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.alarmWithSnoozeCategory, actions: [snooze, stop],
                                   intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: Self.alarmCategory, actions: [stop],
                                   intentIdentifiers: [], options: []),
        ])
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
    }

    /// Replaces every pending notification with a fresh plan.
    func reschedule(alarms: [Alarm], now: Date = Date()) async {
        cancelAll()

        let alarmsByID = Dictionary(uniqueKeysWithValues: alarms.map { ($0.id, $0) })
        for plan in planner.plan(for: alarms, now: now) {
            guard let alarm = alarmsByID[plan.alarmID] else { continue }
            let request = UNNotificationRequest(identifier: plan.identifier,
                                                content: content(for: alarm, kind: plan.kind),
                                                trigger: trigger(for: plan.trigger))
            try? await center.add(request)
        }
    }

    private func content(for alarm: Alarm, kind: PlannedNotification.Kind) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = alarm.displayLabel
        content.body = TimeFormatting.string(hour: alarm.hour, minute: alarm.minute)
        if let file = alarm.sound.fileName {
            content.sound = UNNotificationSound(named: UNNotificationSoundName(file))
        }
        switch kind {
        case .alarm: break
        case .snooze: content.subtitle = "Snoozed"
        case .backup: content.subtitle = "Backup ring"
        }
        content.categoryIdentifier = alarm.snoozeEnabled && kind != .backup ? Self.alarmWithSnoozeCategory : Self.alarmCategory
        content.userInfo = [Self.alarmIDKey: alarm.id.uuidString, Self.isBackupKey: kind == .backup]
        content.interruptionLevel = .timeSensitive
        return content
    }

    private func trigger(for trigger: PlannedNotification.Trigger) -> UNNotificationTrigger {
        switch trigger {
        case let .weekly(day, hour, minute):
            var components = DateComponents()
            components.weekday = day.rawValue
            components.hour = hour
            components.minute = minute
            return UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        case let .once(date):
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second],
                                                             from: date)
            return UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        }
    }
}
