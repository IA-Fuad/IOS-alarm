import Foundation

/// Pure date math for alarms: upcoming ring times and the "skip next N" feature.
///
/// A one-time alarm (no repeat days) is treated as a daily alarm for skipping:
/// skipping it N times means it rings once, N days later than it otherwise would.
struct AlarmScheduleCalculator {
    var calendar: Calendar = .current

    /// Calls `body` with each scheduled time strictly after `date`, in order, until it returns `false`.
    func forEachOccurrence(hour: Int, minute: Int, weekdays: Set<Weekday>, after date: Date,
                           _ body: (Date) -> Bool) {
        var day = calendar.startOfDay(for: date)
        // 10 years is a generous upper bound; the loop normally exits after a few iterations.
        for _ in 0..<3660 {
            if let weekday = Weekday(rawValue: calendar.component(.weekday, from: day)),
               weekdays.isEmpty || weekdays.contains(weekday),
               let candidate = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
               candidate > date {
                if !body(candidate) { return }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return }
            day = next
        }
    }

    func occurrences(hour: Int, minute: Int, weekdays: Set<Weekday>, after date: Date, limit: Int) -> [Date] {
        guard limit > 0 else { return [] }
        var result: [Date] = []
        forEachOccurrence(hour: hour, minute: minute, weekdays: weekdays, after: date) {
            result.append($0)
            return result.count < limit
        }
        return result
    }

    func occurrences(of alarm: Alarm, after date: Date, limit: Int) -> [Date] {
        occurrences(hour: alarm.hour, minute: alarm.minute, weekdays: alarm.repeatDays, after: date, limit: limit)
    }

    /// What skipping the next `count` scheduled times would do: the silenced times and
    /// the first time that rings again (which becomes the alarm's `resumeDate`).
    func skipPreview(for alarm: Alarm, skipping count: Int, after now: Date) -> (skipped: [Date], resume: Date?) {
        guard count > 0 else { return ([], nil) }
        let upcoming = occurrences(of: alarm, after: now, limit: count + 1)
        let skipped = Array(upcoming.prefix(count))
        return (skipped, upcoming.count > count ? upcoming[count] : nil)
    }

    func resumeDate(for alarm: Alarm, skipping count: Int, after now: Date) -> Date? {
        skipPreview(for: alarm, skipping: count, after: now).resume
    }

    /// Scheduled times that are still going to be silenced.
    func skippedOccurrences(of alarm: Alarm, now: Date) -> [Date] {
        guard alarm.isEnabled, let resume = alarm.resumeDate, resume > now else { return [] }
        var result: [Date] = []
        forEachOccurrence(hour: alarm.hour, minute: alarm.minute, weekdays: alarm.repeatDays, after: now) {
            guard $0 < resume else { return false }
            result.append($0)
            return true
        }
        return result
    }

    /// The next time this alarm will actually ring, taking skips into account.
    func nextFireDate(of alarm: Alarm, after now: Date) -> Date? {
        guard alarm.isEnabled else { return nil }
        if !alarm.isRepeating, let armed = alarm.armedFireDate {
            return armed > now ? armed : nil
        }
        if let resume = alarm.resumeDate, resume > now {
            return resume
        }
        return occurrences(of: alarm, after: now, limit: 1).first
    }
}

/// One local notification the app wants pending.
struct PlannedNotification: Equatable {
    enum Trigger: Equatable {
        /// Repeats every week on this day, forever.
        case weekly(Weekday, hour: Int, minute: Int)
        /// Fires once at this exact time.
        case once(Date)
    }

    var identifier: String
    var alarmID: UUID
    var trigger: Trigger
    var firstFireDate: Date
}

/// Turns alarms into pending notifications.
///
/// Normal repeating alarms use one repeating weekly trigger per day, so they keep
/// working even if the app is never opened. While a skip is active, each weekday
/// whose next occurrence is skipped gets a few dated one-off triggers starting at
/// the resume date instead; every other weekday keeps its weekly trigger. The next
/// time the app runs after the skip ends, everything goes back to weekly triggers.
struct NotificationPlanner {
    var calculator = AlarmScheduleCalculator()
    /// How many weeks of dated triggers to pre-schedule for a skipped weekday.
    var datedWeeksForSkippedDay = 6
    /// iOS keeps at most 64 pending notifications per app; leave room for snoozes.
    var maxRequests = 60

    func plan(for alarms: [Alarm], now: Date) -> [PlannedNotification] {
        var plans: [PlannedNotification] = []
        for alarm in alarms where alarm.isEnabled {
            let base = alarm.id.uuidString
            guard alarm.isRepeating else {
                if let date = calculator.nextFireDate(of: alarm, after: now) {
                    plans.append(.init(identifier: "\(base)-once", alarmID: alarm.id,
                                       trigger: .once(date), firstFireDate: date))
                }
                continue
            }

            let resume = alarm.resumeDate.flatMap { $0 > now ? $0 : nil }
            for day in alarm.repeatDays.sorted() {
                guard let next = calculator.occurrences(hour: alarm.hour, minute: alarm.minute,
                                                        weekdays: [day], after: now, limit: 1).first
                else { continue }

                if let resume, next < resume {
                    let dates = calculator.occurrences(hour: alarm.hour, minute: alarm.minute, weekdays: [day],
                                                       after: resume.addingTimeInterval(-1),
                                                       limit: datedWeeksForSkippedDay)
                    for date in dates {
                        plans.append(.init(identifier: "\(base)-d\(Int(date.timeIntervalSince1970))",
                                           alarmID: alarm.id, trigger: .once(date), firstFireDate: date))
                    }
                } else {
                    plans.append(.init(identifier: "\(base)-w\(day.rawValue)", alarmID: alarm.id,
                                       trigger: .weekly(day, hour: alarm.hour, minute: alarm.minute),
                                       firstFireDate: next))
                }
            }
        }
        return Array(plans.sorted { $0.firstFireDate < $1.firstFireDate }.prefix(maxRequests))
    }
}
