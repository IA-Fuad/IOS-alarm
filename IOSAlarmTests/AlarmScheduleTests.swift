import XCTest
@testable import IOSAlarm

final class AlarmScheduleTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()

    private var calculator: AlarmScheduleCalculator { AlarmScheduleCalculator(calendar: calendar) }

    /// 30 Nov 2026 is a Monday.
    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, month: Int = 11) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private func alarm(days: Set<Weekday>, resume: Date? = nil) -> Alarm {
        var alarm = Alarm(hour: 7, minute: 0, repeatDays: days)
        alarm.resumeDate = resume
        return alarm
    }

    func testSkipOneDailyAlarm() {
        let now = date(30, 8) // Monday 8:00, today's alarm already rang
        let daily = alarm(days: Set(Weekday.allCases))
        let preview = calculator.skipPreview(for: daily, skipping: 1, after: now)
        XCTAssertEqual(preview.skipped, [date(1, 7, month: 12)])  // Tuesday
        XCTAssertEqual(preview.resume, date(2, 7, month: 12))     // Wednesday
    }

    func testSkipTwoWeekdayAlarmsAcrossWeekend() {
        let now = date(27, 8) // Friday 8:00
        let weekdays = alarm(days: Weekday.weekdays)
        let preview = calculator.skipPreview(for: weekdays, skipping: 2, after: now)
        XCTAssertEqual(preview.skipped, [date(30, 7), date(1, 7, month: 12)]) // Mon, Tue
        XCTAssertEqual(preview.resume, date(2, 7, month: 12))                 // Wed
    }

    func testSkippedCountCountsDownAndEnds() {
        let skipping = alarm(days: Set(Weekday.allCases), resume: date(3, 7, month: 12))
        XCTAssertEqual(calculator.skippedOccurrences(of: skipping, now: date(30, 8)).count, 2)
        XCTAssertEqual(calculator.skippedOccurrences(of: skipping, now: date(1, 8, month: 12)).count, 1)
        XCTAssertEqual(calculator.skippedOccurrences(of: skipping, now: date(2, 8, month: 12)).count, 0)
        XCTAssertEqual(calculator.nextFireDate(of: skipping, after: date(30, 8)), date(3, 7, month: 12))
    }

    func testPlannerUsesDatedTriggersOnlyForSkippedWeekday() {
        let now = date(30, 8) // Monday
        let daily = alarm(days: Set(Weekday.allCases), resume: date(2, 7, month: 12)) // Tuesday skipped
        let planner = NotificationPlanner(calculator: calculator, datedWeeksForSkippedDay: 6, maxRequests: 60)
        let plan = planner.plan(for: [daily], now: now)

        let weekly = plan.compactMap { item -> Weekday? in
            if case let .weekly(day, _, _) = item.trigger { return day }
            return nil
        }
        let dated = plan.compactMap { item -> Date? in
            if case let .once(date) = item.trigger { return date }
            return nil
        }
        XCTAssertEqual(Set(weekly), Set(Weekday.allCases).subtracting([.tuesday]))
        XCTAssertEqual(dated.count, 6)
        XCTAssertEqual(dated.first, date(8, 7, month: 12)) // following Tuesday
        XCTAssertFalse(dated.contains(date(1, 7, month: 12)))
    }

    func testPlannerReturnsToWeeklyAfterSkipEnds() {
        let daily = alarm(days: Set(Weekday.allCases), resume: date(2, 7, month: 12))
        let planner = NotificationPlanner(calculator: calculator)
        let plan = planner.plan(for: [daily], now: date(1, 8, month: 12)) // Tuesday after the skipped time
        XCTAssertEqual(plan.count, 7)
        XCTAssertTrue(plan.allSatisfy { if case .weekly = $0.trigger { true } else { false } })
    }

    func testOneTimeAlarmSkipRingsOnceLater() {
        var oneTime = Alarm(hour: 6, minute: 30)
        let now = date(30, 22)
        oneTime.resumeDate = calculator.resumeDate(for: oneTime, skipping: 2, after: now)
        oneTime.armedFireDate = oneTime.resumeDate
        XCTAssertEqual(oneTime.resumeDate, date(3, 6, 30, month: 12))

        let plan = NotificationPlanner(calculator: calculator).plan(for: [oneTime], now: now)
        XCTAssertEqual(plan.map(\.trigger), [.once(date(3, 6, 30, month: 12))])
    }

    func testDisabledAlarmIsNotScheduled() {
        var off = alarm(days: Weekday.weekdays)
        off.isEnabled = false
        XCTAssertTrue(NotificationPlanner(calculator: calculator).plan(for: [off], now: date(30)).isEmpty)
    }

    func testRepeatSummaries() {
        XCTAssertEqual(Set<Weekday>().summary(calendar: calendar), "Never")
        XCTAssertEqual(Set(Weekday.allCases).summary(calendar: calendar), "Every day")
        XCTAssertEqual(Weekday.weekdays.summary(calendar: calendar), "Weekdays")
        XCTAssertEqual(Weekday.weekend.rowSummary(calendar: calendar), "weekends")
        XCTAssertEqual(Set([Weekday.monday]).summary(calendar: calendar), "Every Monday")
        XCTAssertEqual(Set([Weekday.monday, .wednesday]).summary(calendar: calendar), "Mon Wed")
    }
}
