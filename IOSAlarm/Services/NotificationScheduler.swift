import Foundation
import UserNotifications

/// Keeps the system's pending local notifications in sync with the alarms.
final class NotificationScheduler {
    static let shared = NotificationScheduler()

    static let alarmCategory = "ALARM"
    static let alarmWithSnoozeCategory = "ALARM_SNOOZE"
    static let snoozeAction = "SNOOZE"
    static let stopAction = "STOP"
    static let alarmIDKey = "alarmID"
    static let snoozeInterval: TimeInterval = 9 * 60
    private static let snoozePrefix = "snooze-"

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

    /// Replaces every pending alarm notification with a fresh plan. Pending snoozes are
    /// kept unless their alarm no longer exists.
    func reschedule(alarms: [Alarm], now: Date = Date()) async {
        let existingIDs = Set(alarms.map(\.id.uuidString))
        let pending = await center.pendingNotificationRequests()
        let obsolete = pending.filter { request in
            guard request.identifier.hasPrefix(Self.snoozePrefix) else { return true }
            let alarmID = request.content.userInfo[Self.alarmIDKey] as? String ?? ""
            return !existingIDs.contains(alarmID)
        }
        center.removePendingNotificationRequests(withIdentifiers: obsolete.map(\.identifier))

        let alarmsByID = Dictionary(uniqueKeysWithValues: alarms.map { ($0.id, $0) })
        for plan in planner.plan(for: alarms, now: now) {
            guard let alarm = alarmsByID[plan.alarmID] else { continue }
            let request = UNNotificationRequest(identifier: plan.identifier,
                                                content: content(for: alarm),
                                                trigger: trigger(for: plan.trigger))
            try? await center.add(request)
        }
    }

    func scheduleSnooze(for alarm: Alarm) async {
        let content = content(for: alarm)
        content.subtitle = "Snoozed"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: Self.snoozeInterval, repeats: false)
        let id = "\(Self.snoozePrefix)\(alarm.id.uuidString)-\(Int(Date().timeIntervalSince1970))"
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    func cancelSnoozes(for alarmID: UUID) async {
        let pending = await center.pendingNotificationRequests()
        let ids = pending
            .filter { $0.identifier.hasPrefix(Self.snoozePrefix + alarmID.uuidString) }
            .map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    private func content(for alarm: Alarm) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = alarm.displayLabel
        content.body = TimeFormatting.string(hour: alarm.hour, minute: alarm.minute)
        if let file = alarm.sound.fileName {
            content.sound = UNNotificationSound(named: UNNotificationSoundName(file))
        }
        content.categoryIdentifier = alarm.snoozeEnabled ? Self.alarmWithSnoozeCategory : Self.alarmCategory
        content.userInfo = [Self.alarmIDKey: alarm.id.uuidString]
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
