import Foundation

/// A day of the week. Raw values match `Calendar.component(.weekday, from:)` (1 = Sunday).
enum Weekday: Int, CaseIterable, Codable, Hashable, Comparable, Identifiable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday

    var id: Int { rawValue }

    static func < (lhs: Weekday, rhs: Weekday) -> Bool { lhs.rawValue < rhs.rawValue }

    static let weekdays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    static let weekend: Set<Weekday> = [.saturday, .sunday]

    func fullName(calendar: Calendar = .current) -> String {
        calendar.weekdaySymbols[rawValue - 1]
    }

    func shortName(calendar: Calendar = .current) -> String {
        calendar.shortWeekdaySymbols[rawValue - 1]
    }

    /// All days, starting from the calendar's first weekday.
    static func ordered(calendar: Calendar = .current) -> [Weekday] {
        let first = calendar.firstWeekday
        return (0..<7).compactMap { Weekday(rawValue: (first - 1 + $0) % 7 + 1) }
    }
}

extension Set where Element == Weekday {
    /// Text shown on the "Repeat" row of the editor ("Never", "Weekdays", "Mon Wed Fri", …).
    func summary(calendar: Calendar = .current) -> String {
        if isEmpty { return "Never" }
        if count == 7 { return "Every day" }
        if self == Weekday.weekdays { return "Weekdays" }
        if self == Weekday.weekend { return "Weekends" }
        if count == 1, let day = first { return "Every \(day.fullName(calendar: calendar))" }
        return Weekday.ordered(calendar: calendar)
            .filter { contains($0) }
            .map { $0.shortName(calendar: calendar) }
            .joined(separator: " ")
    }

    /// Text appended to the label in the alarm list ("Alarm, weekdays"). `nil` for one-time alarms.
    func rowSummary(calendar: Calendar = .current) -> String? {
        if isEmpty { return nil }
        if count == 7 { return "every day" }
        if self == Weekday.weekdays { return "weekdays" }
        if self == Weekday.weekend { return "weekends" }
        if count == 1, let day = first { return "every \(day.fullName(calendar: calendar))" }
        return summary(calendar: calendar)
    }
}
