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

    // MARK: Backup ring

    private func backups(_ alarm: Alarm, now: Date) -> [PlannedNotification] {
        NotificationPlanner(calculator: calculator).plan(for: [alarm], now: now).filter { $0.kind == .backup }
    }

    func testBackupIsOffByDefaultAndOldAlarmsStillLoad() throws {
        XCTAssertTrue(backups(alarm(days: Weekday.weekdays), now: date(30)).isEmpty)
        let old = """
        [{"id":"F19F3F28-0277-4DDE-AEA6-874D5BAEF2F5","hour":7,"minute":0,"label":"","repeatDays":[2],
          "soundID":"chime","snoozeEnabled":true,"isEnabled":true}]
        """
        let decoded = try JSONDecoder().decode([Alarm].self, from: Data(old.utf8))
        XCTAssertEqual(decoded.first?.backupRingEnabled, false)
    }

    func testBackupStaysScheduledUntilConfirmed() {
        var daily = alarm(days: Set(Weekday.allCases))
        daily.backupRingEnabled = true
        let now = date(30, 7, 2) // Monday, two minutes after ringing
        XCTAssertEqual(calculator.pendingBackup(of: daily, now: now), date(30, 7, 5))
        XCTAssertEqual(backups(daily, now: now).first?.trigger, .weekly(.monday, hour: 7, minute: 5))
        XCTAssertEqual(backups(daily, now: now).first?.firstFireDate, date(30, 7, 5))
        XCTAssertNil(calculator.pendingBackup(of: daily, now: date(30, 7, 5)))

        daily.backupHandledThrough = now
        XCTAssertNil(calculator.pendingBackup(of: daily, now: now))
        let confirmed = backups(daily, now: now)
        XCTAssertEqual(confirmed.first?.firstFireDate, date(1, 7, 5, month: 12)) // Tuesday still has its backup
        XCTAssertTrue(confirmed.contains { $0.trigger == .once(date(7, 7, 5, month: 12)) }) // and next Monday
    }

    func testBackupFollowsSkip() {
        var daily = alarm(days: Set(Weekday.allCases), resume: date(2, 7, month: 12)) // Tuesday skipped
        daily.backupRingEnabled = true
        let dates = backups(daily, now: date(30, 8)).map(\.firstFireDate)
        XCTAssertFalse(dates.contains(date(1, 7, 5, month: 12)))
        XCTAssertEqual(dates.first, date(2, 7, 5, month: 12))
        XCTAssertNil(calculator.pendingBackup(of: daily, now: date(1, 7, 2, month: 12)))
    }

    func testBackupAfterMidnightMovesToNextWeekday() {
        var late = Alarm(hour: 23, minute: 58, repeatDays: [.saturday])
        late.backupRingEnabled = true
        XCTAssertEqual(backups(late, now: date(30)).map(\.trigger), [.weekly(.sunday, hour: 0, minute: 3)])
    }

    func testSnoozeAndMovedBackupArePlannedEvenWhenOneTimeAlarmIsOff() {
        var oneTime = Alarm(hour: 7, minute: 0)
        oneTime.isEnabled = false
        oneTime.backupRingEnabled = true
        oneTime.snoozedUntil = date(30, 7, 9)
        oneTime.backupDate = date(30, 7, 14)
        let plan = NotificationPlanner(calculator: calculator).plan(for: [oneTime], now: date(30, 7, 1))
        XCTAssertEqual(plan.map(\.kind), [.snooze, .backup])
        XCTAssertEqual(plan.map(\.firstFireDate), [date(30, 7, 9), date(30, 7, 14)])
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
