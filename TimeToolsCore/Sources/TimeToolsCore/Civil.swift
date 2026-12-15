import Foundation

/// A rule the inputs broke (Kotlin's IllegalArgumentException).
public struct TimeToolsError: Error, Equatable, LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

@inline(__always) func require(_ condition: Bool, _ message: @autoclosure () -> String) throws {
    if !condition { throw TimeToolsError(message()) }
}

/// A calendar date with no time or time zone (java.time.LocalDate), proleptic Gregorian.
public struct CivilDate: Hashable, Comparable, Codable, CustomStringConvertible, Sendable {
    public let year: Int, month: Int, day: Int

    public init(_ year: Int, _ month: Int, _ day: Int) { self.year = year; self.month = month; self.day = day }

    /// "yyyy-MM-dd"
    public init?(iso: String) {
        let p = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]), (1...CivilDate.daysIn(p[0], p[1])).contains(p[2]) else { return nil }
        self.init(p[0], p[1], p[2])
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    public static func isLeap(_ y: Int) -> Bool { (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 }
    public static func daysIn(_ y: Int, _ m: Int) -> Int {
        switch m { case 2: return isLeap(y) ? 29 : 28; case 4, 6, 9, 11: return 30; default: return 31 }
    }

    /// Days since 1970-01-01 (Howard Hinnant's days_from_civil).
    public var epochDay: Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (month + 9) % 12
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    public init(epochDay z0: Int) {
        let z = z0 + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        self.init(yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }

    /// 1 = Monday … 7 = Sunday (ISO), like java.time.DayOfWeek.
    public var isoWeekday: Int { ((epochDay % 7 + 7) % 7 + 3) % 7 + 1 }

    public func plusDays(_ n: Int) -> CivilDate { CivilDate(epochDay: epochDay + n) }

    /// Adds months, clamping the day to the month's length (31 Jan + 1 month = 28/29 Feb).
    public func plusMonths(_ n: Int) -> CivilDate {
        let total = year * 12 + (month - 1) + n
        let y = Int((Double(total) / 12).rounded(.down))
        let m = total - y * 12 + 1
        return CivilDate(y, m, min(day, CivilDate.daysIn(y, m)))
    }

    var prolepticMonth: Int { year * 12 + month - 1 }
    public static func < (a: CivilDate, b: CivilDate) -> Bool { a.epochDay < b.epochDay }
    public static func daysBetween(_ a: CivilDate, _ b: CivilDate) -> Int { b.epochDay - a.epochDay }

    /// First day of the month.
    public var startOfMonth: CivilDate { CivilDate(year, month, 1) }
    public var lengthOfMonth: Int { CivilDate.daysIn(year, month) }

    public static func today(_ calendar: Calendar = .current) -> CivilDate { CivilDate(Date(), calendar) }

    public init(_ date: Date, _ calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(c.year!, c.month!, c.day!)
    }

    public func at(_ time: ClockTime) -> CivilDateTime { CivilDateTime(self, time) }
}

/// A clock time as seconds since midnight (java.time.LocalTime).
public struct ClockTime: Hashable, Comparable, Codable, Sendable {
    public let secondOfDay: Int
    public init(secondOfDay: Int) { self.secondOfDay = ((secondOfDay % 86_400) + 86_400) % 86_400 }
    public init(_ hour: Int, _ minute: Int, _ second: Int = 0) { self.init(secondOfDay: hour * 3600 + minute * 60 + second) }
    public static let midnight = ClockTime(0, 0)
    public var hour: Int { secondOfDay / 3600 }
    public var minute: Int { secondOfDay % 3600 / 60 }
    public var second: Int { secondOfDay % 60 }
    public static func < (a: ClockTime, b: ClockTime) -> Bool { a.secondOfDay < b.secondOfDay }

    /// "HH:mm" or "HH:mm:ss" (java.time.LocalTime.toString).
    public var iso: String { second == 0 ? String(format: "%02d:%02d", hour, minute) : String(format: "%02d:%02d:%02d", hour, minute, second) }
    public init?(iso: String) {
        let p = iso.split(separator: ":").compactMap { Int($0) }
        guard p.count >= 2, (0..<24).contains(p[0]), (0..<60).contains(p[1]) else { return nil }
        self.init(p[0], p[1], p.count > 2 ? p[2] : 0)
    }

    public func plusMinutes(_ m: Int) -> ClockTime { ClockTime(secondOfDay: secondOfDay + m * 60) }

    /// "9:05 PM" or "21:05".
    public func formatted(use24h: Bool) -> String {
        if use24h { return String(format: "%02d:%02d", hour, minute) }
        let h12 = hour % 12 == 0 ? 12 : hour % 12
        return String(format: "%d:%02d %@", h12, minute, hour < 12 ? "AM" : "PM")
    }

    public static func now(_ calendar: Calendar = .current) -> ClockTime {
        let c = calendar.dateComponents([.hour, .minute], from: Date())
        return ClockTime(c.hour ?? 0, c.minute ?? 0)
    }
}

/// A date and time with no time zone (java.time.LocalDateTime), to the second.
public struct CivilDateTime: Hashable, Comparable, Codable, CustomStringConvertible, Sendable {
    public let date: CivilDate
    public let time: ClockTime

    public init(_ date: CivilDate, _ time: ClockTime) { self.date = date; self.time = time }

    /// Seconds since 1970-01-01T00:00 in this (zone-less) calendar.
    public var epochSecond: Int { date.epochDay * 86_400 + time.secondOfDay }
    public init(epochSecond s: Int) {
        let day = Int((Double(s) / 86_400).rounded(.down))
        self.init(CivilDate(epochDay: day), ClockTime(secondOfDay: s - day * 86_400))
    }

    public func plusSeconds(_ n: Int) -> CivilDateTime { CivilDateTime(epochSecond: epochSecond + n) }
    public func plusMinutes(_ n: Int) -> CivilDateTime { plusSeconds(n * 60) }
    public func plusHours(_ n: Int) -> CivilDateTime { plusSeconds(n * 3600) }
    public func plusDays(_ n: Int) -> CivilDateTime { CivilDateTime(date.plusDays(n), time) }
    public func plusMonths(_ n: Int) -> CivilDateTime { CivilDateTime(date.plusMonths(n), time) }

    public static func < (a: CivilDateTime, b: CivilDateTime) -> Bool { a.epochSecond < b.epochSecond }

    /// "2026-11-27T22:00" or "2026-11-27T22:00:30" (java.time.LocalDateTime.toString).
    public var description: String { date.description + "T" + time.iso }
    public init?(iso: String) {
        let parts = iso.split(separator: "T")
        guard parts.count == 2, let d = CivilDate(iso: String(parts[0])), let t = ClockTime(iso: String(parts[1])) else { return nil }
        self.init(d, t)
    }

    public init(_ date: Date, _ calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        self.init(CivilDate(c.year!, c.month!, c.day!), ClockTime(c.hour!, c.minute!, c.second!))
    }

    public static func now(_ calendar: Calendar = .current) -> CivilDateTime { CivilDateTime(Date(), calendar) }

    /// This wall time in the given calendar's time zone (for notifications and pickers).
    public func date(_ calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: date.year, month: date.month, day: date.day, hour: time.hour, minute: time.minute, second: time.second)) ?? Date()
    }
}

public extension CivilDate {
    /// Midday on this date in the given calendar (for date pickers).
    func date(_ calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }
}
