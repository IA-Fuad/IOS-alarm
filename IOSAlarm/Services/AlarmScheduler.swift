import Foundation

/// Schedules rings as system alarms (AlarmKit) on iOS 26 and later, which ring in silent mode and
/// Focus. Falls back to local notifications on older versions or if the user says no to alarms.
@MainActor
final class AlarmScheduler {
    static let shared = AlarmScheduler()

    private let notifications = NotificationScheduler.shared

    func requestAuthorization() async {
        if #available(iOS 26.0, *), await AlarmKitScheduler.shared.requestAuthorization() { return }
        await notifications.requestAuthorization()
    }

    func reschedule(alarms: [Alarm]) async {
        if #available(iOS 26.0, *) {
            if AlarmKitScheduler.shared.isAuthorized {
                notifications.cancelAll()
                await AlarmKitScheduler.shared.reschedule(alarms: alarms)
                return
            }
            AlarmKitScheduler.shared.cancelAll()
        }
        await notifications.reschedule(alarms: alarms)
    }

    /// Alarms that the system is snoozing right now.
    var snoozedAlarmIDs: Set<UUID> {
        if #available(iOS 26.0, *) { return AlarmKitScheduler.shared.snoozedAlarmIDs }
        return []
    }

    /// Stops this alarm if the system is ringing or snoozing it.
    func stopRinging(_ alarmID: UUID) {
        if #available(iOS 26.0, *) { AlarmKitScheduler.shared.stopRinging(alarmID) }
    }

    /// Calls `onChange` whenever a system alarm is added, removed, or starts or stops ringing.
    func observeChanges(_ onChange: () -> Void) async {
        if #available(iOS 26.0, *) { await AlarmKitScheduler.shared.observeChanges(onChange) }
    }
}
