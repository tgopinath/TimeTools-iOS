import XCTest
@testable import TimeToolsCore

// Ported from the Android app's tests (apps/time-tools/src/test), same cases and expected values.

private func dt(_ s: String) -> CivilDateTime { CivilDateTime(iso: s)! }
private func t(_ s: String) -> ClockTime { ClockTime(iso: s)! }
private func d(_ s: String) -> CivilDate { CivilDate(iso: s)! }
private func tz(_ id: String) -> TimeZone { TimeZone(identifier: id)! }
private func instant(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

final class AlarmMathTests: XCTestCase {
    // 2026-11-27 is a Friday.
    func testOnceLaterToday() { XCTAssertEqual(dt("2026-11-27T22:00"), AlarmMath.next(hour: 22, minute: 0, mask: 0, now: dt("2026-11-27T21:00"))) }
    func testOnceTomorrowWhenPassed() { XCTAssertEqual(dt("2026-11-28T07:00"), AlarmMath.next(hour: 7, minute: 0, mask: 0, now: dt("2026-11-27T07:00"))) }
    func testWeekdaysSkipWeekend() {
        let weekdays = AlarmMath.maskOf([1, 2, 3, 4, 5])
        XCTAssertEqual(0b0011111, weekdays)
        XCTAssertEqual(dt("2026-11-30T06:30"), AlarmMath.next(hour: 6, minute: 30, mask: weekdays, now: dt("2026-11-27T08:00")))
        XCTAssertEqual("Weekdays", AlarmMath.describeDays(weekdays))
    }
    func testMaskRoundTrip() { XCTAssertEqual([7, 3], AlarmMath.daysOf(AlarmMath.maskOf([7, 3]))) }
    func testUntilText() {
        XCTAssertEqual("7 h 30 min", AlarmMath.untilText(from: dt("2026-11-27T23:00"), to: dt("2026-11-28T06:30")))
        XCTAssertEqual("7 h 31 min", AlarmMath.untilText(from: dt("2026-11-27T22:59:30"), to: dt("2026-11-28T06:30"))) // partial minute rounds up
        XCTAssertEqual("1 d 1 min", AlarmMath.untilText(from: dt("2026-11-27T07:00"), to: dt("2026-11-28T07:01")))
    }
    func testDescribeOtherDays() { XCTAssertEqual("Wed, Sun", AlarmMath.describeDays(AlarmMath.maskOf([7, 3]))) }
}

final class TimerAndPomodoroTests: XCTestCase {
    func testRemainingWhileRunningAndPaused() {
        XCTAssertEqual(30_000, TimerMath.remaining(endsAt: 100_000, remainingMs: 999, now: 70_000))
        XCTAssertEqual(0, TimerMath.remaining(endsAt: 100_000, remainingMs: 999, now: 200_000))
        XCTAssertEqual(999, TimerMath.remaining(endsAt: nil, remainingMs: 999, now: 200_000))
    }
    func testFormat() { XCTAssertEqual("1:01:05", TimerMath.format(3_665_000)); XCTAssertEqual("00:09.5", TimerMath.format(9_500, showTenths: true)) }
    func testStopwatchAndLaps() {
        XCTAssertEqual(15_000, TimerMath.stopwatchElapsed(running: true, accumulatedMs: 10_000, startedAt: 1_000, now: 6_000))
        XCTAssertEqual([5, 7, 3], TimerMath.lapDurations([5, 12, 15]))
    }
    func testPomodoroLongBreakEveryFourth() {
        XCTAssertEqual(.shortBreak, PomodoroMath.nextPhase(.work, completedWorkSessions: 1, longEvery: 4))
        XCTAssertEqual(.longBreak, PomodoroMath.nextPhase(.work, completedWorkSessions: 4, longEvery: 4))
        XCTAssertEqual(.work, PomodoroMath.nextPhase(.longBreak, completedWorkSessions: 4, longEvery: 4))
    }
    func testPomodoroAdvance() {
        var r = PomodoroRun()
        r.endsAt = 1_000
        let next = r.advanced(now: 1_000)
        XCTAssertEqual(.shortBreak, next.phase); XCTAssertEqual(1, next.completedWork); XCTAssertNil(next.endsAt); XCTAssertEqual(5 * 60_000, next.remainingMs)
        r.autoStart = true
        XCTAssertEqual(1_000 + 5 * 60_000, r.advanced(now: 1_000).endsAt)
    }
}

final class WorldAndMeetingTests: XCTestCase {
    let at = instant("2026-11-27T12:00:00Z")

    func testSearchFindsAliasesAndIds() {
        XCTAssertTrue(WorldClockMath.search("mumbai").contains { $0.zoneId == "Asia/Kolkata" })
        XCTAssertTrue(WorldClockMath.search("new york").contains { $0.zoneId == "America/New_York" })
        XCTAssertEqual("San Francisco", WorldClockMath.search("san fr").first?.city)
    }
    func testOffsets() {
        XCTAssertEqual("GMT+5:30", WorldClockMath.offsetLabel(tz("Asia/Kolkata"), at: at))
        XCTAssertEqual("GMT−5", WorldClockMath.offsetLabel(tz("America/New_York"), at: at))
        XCTAssertEqual("10 h 30 min behind", WorldClockMath.difference(tz("America/New_York"), home: tz("Asia/Kolkata"), at: at))
        XCTAssertEqual("Same time", WorldClockMath.difference(tz("Asia/Kolkata"), home: tz("Asia/Kolkata"), at: at))
    }
    func testDayLabelAcrossDateLine() {
        XCTAssertEqual("Tomorrow", WorldClockMath.dayLabel(tz("Pacific/Auckland"), home: tz("America/Los_Angeles"), at: instant("2026-11-27T20:00:00Z")))
    }
    func testMeetingConversion() {
        let r = MeetingMath.convert(date: d("2026-11-30"), start: t("19:30"), end: t("20:30"), hostZone: tz("Asia/Kolkata"), zones: [tz("Europe/London"), tz("America/New_York")])
        XCTAssertEqual(t("14:00"), r[0].start.time); XCTAssertTrue(r[0].withinWorkHours)
        XCTAssertEqual(t("09:00"), r[1].start.time); XCTAssertTrue(r[1].withinWorkHours)
        let late = MeetingMath.convert(date: d("2026-11-30"), start: t("22:00"), end: t("23:00"), hostZone: tz("Asia/Kolkata"), zones: [tz("Asia/Tokyo")])
        XCTAssertFalse(late[0].withinWorkHours) // 01:30 next day in Tokyo
    }
    func testCityCatalogueIsLarge() { XCTAssertGreaterThan(WorldClockMath.all.count, 300) }
}

final class CalculatorsTests: XCTestCase {
    func testWorkHoursWithOvernightAndOvertime() throws {
        let r = try WorkHoursMath.calculate([WorkSession(t("09:00"), t("13:00")), WorkSession(t("22:00"), t("02:00"))], breakMinutes: 30, standardMinutes: 480)
        XCTAssertEqual(480 - 30, r.workedMinutes); XCTAssertEqual(30, r.shortfallMinutes)
        XCTAssertEqual(60, try WorkHoursMath.calculate([WorkSession(t("08:00"), t("18:00"))], breakMinutes: 60, standardMinutes: 480).overtimeMinutes)
        XCTAssertThrowsError(try WorkHoursMath.calculate([WorkSession(t("09:00"), t("10:00"))], breakMinutes: 90, standardMinutes: 480))
    }
    func testSleepCycles() {
        let bed = SleepMath.bedtimes(for: t("07:30")).first!
        XCTAssertEqual(t("22:15"), bed.0); XCTAssertEqual(6, bed.1)
        let wake = SleepMath.wakeTimes(for: t("23:30")).first! // 23:30 + 15 min + 6 × 90 min
        XCTAssertEqual(t("08:45"), wake.0); XCTAssertEqual(6, wake.1)
        XCTAssertEqual(480, SleepMath.duration(bed: t("23:00"), wake: t("07:00")))
    }
    func testTravel() throws {
        let r = try TravelMath.calculate(distanceKm: 150, speedKmh: 60, departure: dt("2026-11-27T08:00"), costPerKm: Decimal(string: "7.5"), stopMinutes: 15)
        XCTAssertEqual(165, r.minutes); XCTAssertEqual(dt("2026-11-27T10:45"), r.arrival); XCTAssertEqual(Decimal(1125), r.cost)
        XCTAssertThrowsError(try TravelMath.calculate(distanceKm: 10, speedKmh: 0, departure: nil, costPerKm: nil))
    }
    func testMilestones() {
        let birth = dt("1990-01-01T00:00")
        XCTAssertEqual(dt("2017-05-19T00:00"), MilestoneMath.reachedAt(birth, 10_000, .days))
        XCTAssertEqual(dt("2021-09-09T01:46:40"), MilestoneMath.reachedAt(birth, 1_000_000_000, .seconds))
        XCTAssertEqual("1 billion seconds", MilestoneMath.label(1_000_000_000, .seconds))
        XCTAssertEqual("10,000 days", MilestoneMath.label(10_000, .days))
    }
    func testLived() {
        let l = MilestoneMath.lived(dt("1990-01-15T10:00"), dt("1990-03-15T09:00"))
        XCTAssertEqual(1, l[.months]) // the second month isn't complete until 10:00
        XCTAssertEqual(58, l[.days])
    }
    func testBirthdays() {
        let today = d("2026-11-27")
        XCTAssertEqual(d("2026-11-27"), DateMath.nextOccurrence(month: 11, day: 27, today: today))
        XCTAssertEqual(d("2027-01-05"), DateMath.nextOccurrence(month: 1, day: 5, today: today))
        XCTAssertEqual(d("2027-02-28"), DateMath.nextOccurrence(month: 2, day: 29, today: today))
        XCTAssertEqual(37, DateMath.yearsOn(startYear: 1990, next: d("2027-01-05")))
        XCTAssertNil(DateMath.yearsOn(startYear: 0, next: today))
    }
    func testCountdown() {
        let r = DateMath.remaining(dt("2026-12-25T00:00"), now: dt("2026-11-27T21:30"))
        XCTAssertEqual(27, r.days); XCTAssertEqual(2, r.hours); XCTAssertEqual(30, r.minutes); XCTAssertFalse(r.passed)
        XCTAssertTrue(DateMath.remaining(dt("2026-01-01T00:00"), now: dt("2026-11-27T00:00")).passed)
    }
}

final class StreakAndReminderTests: XCTestCase {
    func testStreakCountsFromYesterdayUntilTodayIsDone() {
        let today = d("2026-11-27")
        let done: Set<CivilDate> = [d("2026-11-24"), d("2026-11-25"), d("2026-11-26"), d("2026-11-20")]
        let s = StreakMath.stats(done, today: today, since: d("2026-11-20"))
        XCTAssertEqual(3, s.current); XCTAssertEqual(3, s.longest); XCTAssertEqual(4, s.totalDays); XCTAssertEqual(50, s.completionPercent)
    }
    func testBirthdayReminderIsYearlyAtNineAndHandlesLeapDay() {
        let spec = Reminders.birthday(id: "5", name: "Asha", month: 2, day: 29, year: 2004, daysBefore: 1, today: d("2026-11-27"))
        XCTAssertTrue(spec.yearly)
        XCTAssertEqual(ClockTime(9, 0), spec.at.time)
        let next = spec.at.date.plusDays(1)
        XCTAssertTrue(next.month == 2 && (next.day == 28 || next.day == 29))
        XCTAssertTrue(spec.text.contains("turning"))
    }
    func testEventReminderTimingAndPastEventsSkipped() {
        let now = dt("2026-11-27T12:00"), tomorrow = d("2026-11-28")
        XCTAssertEqual(CivilDateTime(tomorrow, t("09:30")), Reminders.event(id: "9", title: "Dentist", notes: "", date: tomorrow, start: t("10:00"), remindBefore: 30, now: now)?.at)
        XCTAssertNil(Reminders.event(id: "10", title: "Old", notes: "", date: d("2026-11-26"), start: t("10:00"), remindBefore: 0, now: now))
        XCTAssertNil(Reminders.event(id: "11", title: "No reminder", notes: "", date: tomorrow, start: nil, remindBefore: nil, now: now))
        XCTAssertEqual(CivilDateTime(tomorrow, t("09:00")), Reminders.event(id: "12", title: "All day", notes: "", date: tomorrow, start: nil, remindBefore: 0, now: now)?.at)
    }
    func testCivilDateTimeIso() {
        XCTAssertEqual("2026-11-27T22:00", dt("2026-11-27T22:00").description)
        XCTAssertEqual("2026-11-27T22:00:30", dt("2026-11-27T22:00:30").description)
        XCTAssertEqual(dt("2026-11-28T00:30"), dt("2026-11-27T23:30").plusMinutes(60))
    }
}
