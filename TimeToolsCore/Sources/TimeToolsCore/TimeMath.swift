import Foundation

// MARK: - Alarms

public enum AlarmMath {
    /// Monday = bit 0 … Sunday = bit 6, as on Android. 0 = rings once.
    public static func maskOf(_ isoDays: Set<Int>) -> Int { isoDays.reduce(0) { $0 | (1 << ($1 - 1)) } }
    public static func daysOf(_ mask: Int) -> Set<Int> { Set((1...7).filter { mask & (1 << ($0 - 1)) != 0 }) }

    /// Next ring strictly after `now`. `mask` 0 = once (today if still ahead, else tomorrow).
    public static func next(hour: Int, minute: Int, mask: Int, now: CivilDateTime) -> CivilDateTime {
        let time = ClockTime(hour, minute)
        let days = daysOf(mask)
        for i in 0...7 {
            let d = now.date.plusDays(i)
            let c = CivilDateTime(d, time)
            if c > now && (days.isEmpty || days.contains(d.isoWeekday)) { return c }
        }
        preconditionFailure("unreachable")
    }

    /// "in 7 h 30 min" style text for the message after setting an alarm. A partial minute rounds up.
    public static func untilText(from: CivilDateTime, to: CivilDateTime) -> String {
        let mins = (max(to.epochSecond - from.epochSecond, 0) + 59) / 60
        let d = mins / 1440, h = mins % 1440 / 60, m = mins % 60
        var parts: [String] = []
        if d > 0 { parts.append("\(d) d") }
        if h > 0 { parts.append("\(h) h") }
        if m > 0 || (d == 0 && h == 0) { parts.append("\(m) min") }
        return parts.joined(separator: " ")
    }

    public static let shortDayNames = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    public static func describeDays(_ mask: Int) -> String {
        switch mask {
        case 0: return "Once"
        case 0b1111111: return "Every day"
        case 0b0011111: return "Weekdays"
        case 0b1100000: return "Weekends"
        default: return daysOf(mask).sorted().map { shortDayNames[$0 - 1] }.joined(separator: ", ")
        }
    }
}

// MARK: - Timers & stopwatch

public enum TimerMath {
    /// Remaining time of a timer: from its end time while running, or its stored remainder while paused (ms).
    public static func remaining(endsAt: Int64?, remainingMs: Int64, now: Int64) -> Int64 {
        if let endsAt { return max(endsAt - now, 0) }
        return remainingMs
    }

    public static func format(_ ms: Int64, showTenths: Bool = false) -> String {
        let total = ms / 1000
        let h = total / 3600, m = total % 3600 / 60, s = total % 60
        let base = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
        return showTenths ? base + "." + String(ms % 1000 / 100) : base
    }

    public static func stopwatchElapsed(running: Bool, accumulatedMs: Int64, startedAt: Int64, now: Int64) -> Int64 {
        accumulatedMs + (running ? max(now - startedAt, 0) : 0)
    }

    /// Lap durations from cumulative split times.
    public static func lapDurations(_ splits: [Int64]) -> [Int64] {
        splits.enumerated().map { i, s in s - (i > 0 ? splits[i - 1] : 0) }
    }
}

// MARK: - Pomodoro

public enum PomodoroPhase: String, Codable, CaseIterable, Sendable {
    case work = "Work", shortBreak = "ShortBreak", longBreak = "LongBreak"
    public var label: String {
        switch self { case .work: return "Focus"; case .shortBreak: return "Short break"; case .longBreak: return "Long break" }
    }
}

public enum PomodoroMath {
    /// After a work session: a long break every `longEvery`th, otherwise a short one. After any break: work.
    public static func nextPhase(_ current: PomodoroPhase, completedWorkSessions: Int, longEvery: Int) -> PomodoroPhase {
        switch current {
        case .work: return completedWorkSessions > 0 && completedWorkSessions % longEvery == 0 ? .longBreak : .shortBreak
        default: return .work
        }
    }
}

/// The current Pomodoro run, saved so it survives the app being closed.
public struct PomodoroRun: Codable, Equatable, Sendable {
    public var phase: PomodoroPhase = .work
    /// Running: wall-clock end of the phase (ms since 1970).
    public var endsAt: Int64?
    /// Paused or not started: time left in the phase.
    public var remainingMs: Int64?
    public var completedWork = 0
    public var workMin = 25, shortMin = 5, longMin = 15, longEvery = 4
    public var autoStart = false

    public init() {}

    public func minutes(for p: PomodoroPhase) -> Int {
        switch p { case .work: return workMin; case .shortBreak: return shortMin; case .longBreak: return longMin }
    }

    /// The phase that follows when the current one ends (or is skipped); `autoStart` decides whether it runs.
    public func advanced(now: Int64) -> PomodoroRun {
        var r = self
        let completed = completedWork + (phase == .work ? 1 : 0)
        let next = PomodoroMath.nextPhase(phase, completedWorkSessions: completed, longEvery: longEvery)
        let nextMs = Int64(minutes(for: next)) * 60_000
        r.phase = next
        r.completedWork = completed
        r.endsAt = autoStart ? now + nextMs : nil
        r.remainingMs = autoStart ? nil : nextMs
        return r
    }
}

// MARK: - World clock

public struct CityZone: Hashable, Identifiable, Sendable {
    public let city: String
    public let zoneId: String
    public var id: String { city + "|" + zoneId }
}

public enum WorldClockMath {
    /// Common names people search for that aren't IANA zone cities.
    static let aliases: [(String, String)] = [
        ("Mumbai", "Asia/Kolkata"), ("Delhi", "Asia/Kolkata"), ("New Delhi", "Asia/Kolkata"), ("Bengaluru", "Asia/Kolkata"), ("Bangalore", "Asia/Kolkata"),
        ("Chennai", "Asia/Kolkata"), ("Hyderabad", "Asia/Kolkata"), ("Pune", "Asia/Kolkata"), ("Ahmedabad", "Asia/Kolkata"), ("India", "Asia/Kolkata"),
        ("San Francisco", "America/Los_Angeles"), ("Seattle", "America/Los_Angeles"), ("Silicon Valley", "America/Los_Angeles"),
        ("Washington", "America/New_York"), ("Boston", "America/New_York"), ("Toronto", "America/Toronto"), ("Houston", "America/Chicago"),
        ("Dallas", "America/Chicago"), ("Beijing", "Asia/Shanghai"), ("Abu Dhabi", "Asia/Dubai"), ("Doha", "Asia/Qatar"), ("Riyadh", "Asia/Riyadh"),
        ("Muscat", "Asia/Muscat"), ("Kathmandu", "Asia/Kathmandu"), ("Colombo", "Asia/Colombo"), ("Dhaka", "Asia/Dhaka"), ("Sydney", "Australia/Sydney"),
        ("Melbourne", "Australia/Melbourne"), ("Auckland", "Pacific/Auckland"), ("Frankfurt", "Europe/Berlin"), ("Munich", "Europe/Berlin"),
        ("Edinburgh", "Europe/London"), ("Manchester", "Europe/London"), ("Geneva", "Europe/Zurich"), ("Kyoto", "Asia/Tokyo"), ("Osaka", "Asia/Tokyo"),
    ]

    static let regions = ["Africa/", "America/", "Asia/", "Atlantic/", "Australia/", "Europe/", "Indian/", "Pacific/"]

    public static let all: [CityZone] = {
        let fromIds = TimeZone.knownTimeZoneIdentifiers
            .filter { id in regions.contains { id.hasPrefix($0) } && !id.hasPrefix("America/Argentina/Comod") }
            .map { CityZone(city: cityName($0), zoneId: $0) }
        var seen = Set<String>()
        return (fromIds + aliases.map { CityZone(city: $0.0, zoneId: $0.1) })
            .filter { seen.insert($0.city + $0.zoneId).inserted }
            .sorted { $0.city < $1.city }
    }()

    /// "America/Los_Angeles" -> "Los Angeles"
    public static func cityName(_ zoneId: String) -> String {
        String(zoneId.split(separator: "/").last ?? Substring(zoneId)).replacingOccurrences(of: "_", with: " ")
    }

    public static func search(_ query: String) -> [CityZone] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return all }
        let qz = q.replacingOccurrences(of: " ", with: "_")
        return all.filter { $0.city.localizedCaseInsensitiveContains(q) || $0.zoneId.localizedCaseInsensitiveContains(qz) }
            .sorted { a, b in
                let pa = a.city.lowercased().hasPrefix(q.lowercased()), pb = b.city.lowercased().hasPrefix(q.lowercased())
                return pa != pb ? pa : a.city < b.city
            }
    }

    static func offset(_ zone: TimeZone, _ at: Date) -> Int { zone.secondsFromGMT(for: at) }

    /// "GMT+5:30", "GMT−5"
    public static func offsetLabel(_ zone: TimeZone, at: Date) -> String {
        let o = offset(zone, at)
        let a = abs(o)
        return "GMT" + (o < 0 ? "−" : "+") + "\(a / 3600)" + (a % 3600 != 0 ? String(format: ":%02d", a % 3600 / 60) : "")
    }

    /// "5 h 30 min ahead" / "9 h 30 min behind" / "Same time" relative to `home`.
    public static func difference(_ zone: TimeZone, home: TimeZone, at: Date) -> String {
        let diff = offset(zone, at) - offset(home, at)
        if diff == 0 { return "Same time" }
        let a = abs(diff), h = a / 3600, m = a % 3600 / 60
        var parts: [String] = []
        if h > 0 { parts.append("\(h) h") }
        if m > 0 { parts.append("\(m) min") }
        return parts.joined(separator: " ") + (diff > 0 ? " ahead" : " behind")
    }

    /// "Today" / "Tomorrow" / "Yesterday" for a zone's local date compared with the home zone.
    public static func dayLabel(_ zone: TimeZone, home: TimeZone, at: Date) -> String {
        let d = CivilDate.daysBetween(localDate(at, home), localDate(at, zone))
        switch d { case 0: return "Today"; case 1: return "Tomorrow"; case -1: return "Yesterday"; default: return "" }
    }

    public static func calendar(_ zone: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }

    public static func localDate(_ at: Date, _ zone: TimeZone) -> CivilDate { CivilDate(at, calendar(zone)) }
    public static func localDateTime(_ at: Date, _ zone: TimeZone) -> CivilDateTime { CivilDateTime(at, calendar(zone)) }
}

// MARK: - Meeting planner

public struct ParticipantTime: Equatable, Sendable {
    public let zoneId: String
    public let start: CivilDateTime
    public let end: CivilDateTime
    public let withinWorkHours: Bool
}

public enum MeetingMath {
    /// Converts a meeting given in `hostZone` to each participant's local time;
    /// 09:00–18:00 on a weekday counts as working hours.
    public static func convert(date: CivilDate, start: ClockTime, end: ClockTime, hostZone: TimeZone, zones: [TimeZone]) -> [ParticipantTime] {
        let hostCal = WorldClockMath.calendar(hostZone)
        let s = CivilDateTime(date, start).date(hostCal)
        let e = CivilDateTime(end > start ? date : date.plusDays(1), end).date(hostCal)
        return zones.map { z in
            let ls = WorldClockMath.localDateTime(s, z), le = WorldClockMath.localDateTime(e, z)
            let work = ls.date.isoWeekday <= 5 && ls.time >= ClockTime(9, 0) && le.date == ls.date && le.time <= ClockTime(18, 0)
            return ParticipantTime(zoneId: z.identifier, start: ls, end: le, withinWorkHours: work)
        }
    }
}

// MARK: - Work hours

public struct WorkSession: Equatable, Codable, Sendable {
    public var start: ClockTime
    public var end: ClockTime
    public init(_ start: ClockTime, _ end: ClockTime) { self.start = start; self.end = end }
}

public struct WorkHoursResult: Equatable {
    public let workedMinutes: Int, grossMinutes: Int, breakMinutes: Int, overtimeMinutes: Int, shortfallMinutes: Int
}

public enum WorkHoursMath {
    /// A session ending earlier than it starts runs past midnight. Breaks can't exceed the time worked.
    public static func calculate(_ sessions: [WorkSession], breakMinutes: Int, standardMinutes: Int) throws -> WorkHoursResult {
        try require(!sessions.isEmpty, "Add at least one session")
        try require(breakMinutes >= 0, "Break can't be negative")
        let gross = sessions.reduce(0) { total, s in
            let m = (s.end.secondOfDay - s.start.secondOfDay) / 60
            return total + (m <= 0 ? m + 1440 : m)
        }
        try require(breakMinutes <= gross, "Break is longer than the time worked")
        let worked = gross - breakMinutes
        return WorkHoursResult(workedMinutes: worked, grossMinutes: gross, breakMinutes: breakMinutes,
                               overtimeMinutes: max(worked - standardMinutes, 0), shortfallMinutes: max(standardMinutes - worked, 0))
    }

    /// "8 h 05 min"
    public static func hm(_ minutes: Int) -> String { "\(minutes / 60) h " + String(format: "%02d min", minutes % 60) }
}

// MARK: - Sleep

public enum SleepMath {
    public static let cycleMinutes = 90
    public static let fallAsleepMinutes = 15

    /// Bedtimes for 6, 5, 4 and 3 full sleep cycles before `wake`, including time to fall asleep.
    public static func bedtimes(for wake: ClockTime) -> [(ClockTime, Int)] {
        [6, 5, 4, 3].map { c in (wake.plusMinutes(-(c * cycleMinutes + fallAsleepMinutes)), c) }
    }

    /// Wake times after going to bed at `bed`: 6 to 3 cycles.
    public static func wakeTimes(for bed: ClockTime) -> [(ClockTime, Int)] {
        [6, 5, 4, 3].map { c in (bed.plusMinutes(fallAsleepMinutes + c * cycleMinutes), c) }
    }

    public static func duration(bed: ClockTime, wake: ClockTime) -> Int {
        let m = (wake.secondOfDay - bed.secondOfDay) / 60
        return m <= 0 ? m + 1440 : m
    }
}

// MARK: - Travel

public enum TransportMode: String, CaseIterable, Identifiable, Sendable {
    case walking = "Walking", cycling = "Cycling", cityDriving = "CityDriving", highway = "Highway"
    case bus = "Bus", train = "Train", flight = "Flight", custom = "Custom"
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .walking: return "Walking"; case .cycling: return "Cycling"; case .cityDriving: return "Car (city)"; case .highway: return "Car (highway)"
        case .bus: return "Bus"; case .train: return "Train"; case .flight: return "Flight"; case .custom: return "Custom"
        }
    }
    public var typicalKmh: Int {
        switch self { case .walking: return 5; case .cycling: return 15; case .cityDriving: return 25; case .highway: return 70; case .bus: return 30; case .train: return 60; case .flight: return 700; case .custom: return 0 }
    }
}

public struct TravelResult: Equatable {
    public let minutes: Int
    public let arrival: CivilDateTime?
    public let cost: Decimal?
}

public enum TravelMath {
    public static func calculate(distanceKm: Decimal, speedKmh: Decimal, departure: CivilDateTime?, costPerKm: Decimal?, stopMinutes: Int = 0) throws -> TravelResult {
        try require(distanceKm > 0, "Distance must be more than zero")
        try require(speedKmh > 0, "Speed must be more than zero")
        var raw = distanceKm * 60 / speedKmh
        var rounded = Decimal()
        NSDecimalRound(&rounded, &raw, 0, .plain)
        let minutes = NSDecimalNumber(decimal: rounded).intValue + stopMinutes
        var cost: Decimal? = nil
        if let costPerKm {
            var c = costPerKm * distanceKm
            var r = Decimal()
            NSDecimalRound(&r, &c, 2, .bankers)
            cost = r
        }
        return TravelResult(minutes: minutes, arrival: departure?.plusMinutes(minutes), cost: cost)
    }
}

// MARK: - Milestones

public enum MilestoneUnit: String, CaseIterable, Identifiable, Codable, Sendable {
    case seconds = "Seconds", minutes = "Minutes", hours = "Hours", days = "Days", weeks = "Weeks", months = "Months"
    public var id: String { rawValue }
    public var label: String { rawValue.lowercased() }
}

public struct Milestone: Identifiable, Equatable {
    public let label: String
    public let amount: Int
    public let unit: MilestoneUnit
    public let at: CivilDateTime
    public var custom = false
    public var customId: String? = nil
    public var id: String { customId ?? "\(amount)-\(unit.rawValue)" }
    public init(label: String, amount: Int, unit: MilestoneUnit, at: CivilDateTime, custom: Bool = false, customId: String? = nil) {
        self.label = label; self.amount = amount; self.unit = unit; self.at = at; self.custom = custom; self.customId = customId
    }
}

public enum MilestoneMath {
    public static let builtin: [(Int, MilestoneUnit)] = [
        (1_000, .days), (5_000, .days), (10_000, .days), (15_000, .days), (20_000, .days), (25_000, .days),
        (1_000, .weeks), (2_000, .weeks), (3_000, .weeks),
        (500, .months), (1_000, .months),
        (100_000, .hours), (250_000, .hours), (500_000, .hours),
        (1_000_000_000, .seconds), (2_000_000_000, .seconds),
        (10_000_000, .minutes), (20_000_000, .minutes),
    ]

    public static func reachedAt(_ birth: CivilDateTime, _ amount: Int, _ unit: MilestoneUnit) -> CivilDateTime {
        switch unit {
        case .seconds: return birth.plusSeconds(amount)
        case .minutes: return birth.plusMinutes(amount)
        case .hours: return birth.plusHours(amount)
        case .days: return birth.plusDays(amount)
        case .weeks: return birth.plusDays(amount * 7)
        case .months: return birth.plusMonths(amount)
        }
    }

    /// Whole units lived (ChronoUnit.X.between on LocalDateTime).
    public static func lived(_ birth: CivilDateTime, _ now: CivilDateTime) -> [MilestoneUnit: Int] {
        let secs = now.epochSecond - birth.epochSecond
        var months = (now.date.prolepticMonth - birth.date.prolepticMonth)
        // A month only counts once its day and time are reached.
        if months > 0 && (now.date.day, now.time.secondOfDay) < (birth.date.day, birth.time.secondOfDay) { months -= 1 }
        return [.days: secs / 86_400, .weeks: secs / 604_800, .months: months, .hours: secs / 3600, .minutes: secs / 60, .seconds: secs]
    }

    public static func grouped(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }

    public static func label(_ amount: Int, _ unit: MilestoneUnit) -> String {
        let n: String
        if amount % 1_000_000_000 == 0 { n = "\(amount / 1_000_000_000) billion" }
        else if amount % 1_000_000 == 0 { n = "\(amount / 1_000_000) million" }
        else { n = grouped(amount) }
        return "\(n) \(unit.label)"
    }
}

// MARK: - Birthdays, anniversaries, countdowns

public enum DateMath {
    /// Next occurrence on or after `today`; 29 Feb falls on 28 Feb in non-leap years.
    public static func nextOccurrence(month: Int, day: Int, today: CivilDate) -> CivilDate {
        func inYear(_ y: Int) -> CivilDate {
            month == 2 && day == 29 && !CivilDate.isLeap(y) ? CivilDate(y, 2, 28) : CivilDate(y, month, day)
        }
        let thisYear = inYear(today.year)
        return thisYear < today ? inYear(today.year + 1) : thisYear
    }

    public static func daysUntil(_ target: CivilDate, today: CivilDate) -> Int { CivilDate.daysBetween(today, target) }

    /// Age (or years together) reached on `next`; nil when the start year is unknown.
    public static func yearsOn(startYear: Int, next: CivilDate) -> Int? { startYear <= 0 ? nil : next.year - startYear }

    public struct Remaining: Equatable {
        public let totalSeconds: Int, days: Int, hours: Int, minutes: Int, passed: Bool
    }

    public static func remaining(_ target: CivilDateTime, now: CivilDateTime) -> Remaining {
        let s = target.epochSecond - now.epochSecond
        let a = abs(s)
        return Remaining(totalSeconds: s, days: a / 86_400, hours: a % 86_400 / 3600, minutes: a % 3600 / 60, passed: s < 0)
    }

    /// "Today", "Tomorrow", "In 5 days"
    public static func daysText(_ n: Int) -> String { n == 0 ? "Today" : (n == 1 ? "Tomorrow" : "In \(n) days") }
}

// MARK: - Streaks

public struct StreakStats: Equatable {
    public let current: Int, longest: Int, totalDays: Int, completionPercent: Int
}

/// Streaks for anything ticked off by day (the shared StreakMath of the Android apps).
public enum StreakMath {
    /// Current streak counts back from today; if today isn't done yet, it counts back from yesterday so an
    /// unfinished day doesn't show the streak as broken until it's over. Completion % is over the days since `since`.
    public static func stats(_ done: Set<CivilDate>, today: CivilDate, since: CivilDate) -> StreakStats {
        var d = done.contains(today) ? today : today.plusDays(-1)
        var current = 0
        while done.contains(d) { current += 1; d = d.plusDays(-1) }
        var longest = 0, run = 0
        var prev: CivilDate?
        for x in done.filter({ !($0 > today) }).sorted() {
            run = (prev.map { CivilDate.daysBetween($0, x) == 1 } ?? false) ? run + 1 : 1
            longest = max(longest, run)
            prev = x
        }
        let start = min(since, done.min() ?? since)
        let span = CivilDate.daysBetween(start, today) + 1
        let inSpan = done.filter { !($0 < start) && !($0 > today) }.count
        return StreakStats(current: current, longest: longest, totalDays: done.count, completionPercent: span <= 0 ? 0 : inSpan * 100 / span)
    }
}

// MARK: - Reminders (birthdays, anniversaries and calendar events remind at 9:00)

public struct ReminderSpec: Equatable {
    public let key: String
    public let title: String
    public let text: String
    public let at: CivilDateTime
    public let yearly: Bool
}

public enum Reminders {
    static let nine = ClockTime(9, 0)

    public static func birthday(id: String, name: String, month: Int, day: Int, year: Int, daysBefore: Int, today: CivilDate) -> ReminderSpec {
        let next = DateMath.nextOccurrence(month: month, day: day, today: today)
        let age = DateMath.yearsOn(startYear: year, next: next)
        let turning = age.map { " — turning \($0)" } ?? ""
        let text = daysBefore == 0 ? "Today" + turning : "In \(daysBefore) day\(daysBefore == 1 ? "" : "s")" + turning
        return ReminderSpec(key: "bday-\(id)", title: "🎂 \(name)'s birthday", text: text, at: CivilDateTime(next.plusDays(-daysBefore), nine), yearly: true)
    }

    public static func anniversary(id: String, title: String, date: CivilDate, daysBefore: Int, today: CivilDate) -> ReminderSpec {
        let next = DateMath.nextOccurrence(month: date.month, day: date.day, today: today)
        let years = next.year - date.year
        return ReminderSpec(key: "anniv-\(id)", title: "🎉 \(title)", text: (daysBefore == 0 ? "Today" : "In \(daysBefore) days") + (years > 0 ? " — \(years) years" : ""),
                            at: CivilDateTime(next.plusDays(-daysBefore), nine), yearly: true)
    }

    /// Nil when there's no reminder or it would be in the past. All-day events remind at 9:00 that day.
    public static func event(id: String, title: String, notes: String, date: CivilDate, start: ClockTime?, remindBefore: Int?, now: CivilDateTime) -> ReminderSpec? {
        guard let before = remindBefore else { return nil }
        let startAt = CivilDateTime(date, start ?? nine)
        let at = start == nil ? startAt : startAt.plusMinutes(-before)
        guard at > now else { return nil }
        return ReminderSpec(key: "event-\(id)", title: title, text: (start.map { "At \($0.iso)" } ?? "Today") + (notes.isEmpty ? "" : " · \(notes)"), at: at, yearly: false)
    }
}
