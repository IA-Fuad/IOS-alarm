import Foundation

struct Alarm: Identifiable, Codable, Equatable, Hashable {
    var id = UUID()
    var hour: Int
    var minute: Int
    var label: String = ""
    /// Empty means a one-time alarm (it switches itself off after ringing, like the Clock app).
    var repeatDays: Set<Weekday> = []
    var soundID: String = AlarmSound.defaultSound.id
    var snoozeEnabled = true
    var isEnabled = true

    /// Skip support: the first scheduled time that will ring again.
    /// Every scheduled time before this date is silenced. Once this date has
    /// passed the skip is cleared and the alarm simply continues as scheduled.
    var resumeDate: Date?

    /// For one-time alarms: the exact moment it was armed for, so the app can
    /// turn it off once that moment has passed.
    var armedFireDate: Date?

    /// Set while the alarm is snoozed: when it rings again.
    var snoozedUntil: Date?

    /// Backup ring setting. Optional so alarms saved before it existed still load; `nil` means off.
    var backupRing: Bool?
    /// Scheduled times up to this moment need no backup ring of their own: the user confirmed
    /// being awake, or the backup was moved to `backupDate`.
    var backupHandledThrough: Date?
    /// A one-off backup ring for an alarm that has already rung (after a snooze or a one-time alarm).
    var backupDate: Date?

    /// How long after the alarm its backup rings.
    static let backupDelay: TimeInterval = 5 * 60
    static let snoozeInterval: TimeInterval = 9 * 60

    /// Ring again a few minutes later unless the user confirms being awake in the app.
    var backupRingEnabled: Bool {
        get { backupRing ?? false }
        set { backupRing = newValue }
    }

    var displayLabel: String { label.trimmingCharacters(in: .whitespaces).isEmpty ? "Alarm" : label }
    var isRepeating: Bool { !repeatDays.isEmpty }
    var sound: AlarmSound { .with(id: soundID) }

    /// Today's date at the alarm's time — used to seed the time picker.
    func timeDate(calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }

    static func newDefault(calendar: Calendar = .current) -> Alarm {
        let parts = calendar.dateComponents([.hour, .minute], from: Date())
        return Alarm(hour: parts.hour ?? 7, minute: parts.minute ?? 0)
    }
}

enum TimeFormatting {
    static var uses12HourClock: Bool {
        (DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")
    }

    /// Splits a time into the big number part and the small AM/PM part, like the Clock app.
    static func parts(hour: Int, minute: Int) -> (time: String, period: String?) {
        guard uses12HourClock else {
            return (String(format: "%02d:%02d", hour, minute), nil)
        }
        let formatter = DateFormatter()
        formatter.locale = .current
        let displayHour = hour % 12 == 0 ? 12 : hour % 12
        return (String(format: "%d:%02d", displayHour, minute), hour < 12 ? formatter.amSymbol : formatter.pmSymbol)
    }

    static func string(hour: Int, minute: Int) -> String {
        let p = parts(hour: hour, minute: minute)
        return p.period.map { "\(p.time) \($0)" } ?? p.time
    }
}
