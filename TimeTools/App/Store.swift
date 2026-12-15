import Foundation
import SwiftData
import TimeToolsCore

// MARK: - Saved records (the Android app's Room tables)

@Model final class HistoryEntry {
    var toolId: String
    var summary: String
    var detail: String
    var payload: String
    var createdAt: Date
    init(toolId: String, summary: String, detail: String, payload: String, createdAt: Date = .now) {
        self.toolId = toolId; self.summary = summary; self.detail = detail; self.payload = payload; self.createdAt = createdAt
    }
}

@Model final class WorldClockCity {
    @Attribute(.unique) var zoneId: String
    var label: String
    var position: Int
    init(zoneId: String, label: String, position: Int) { self.zoneId = zoneId; self.label = label; self.position = position }
}

/// A countdown timer. While running, `endsAt` is the wall-clock end (ms), so it keeps going when the app is closed;
/// while paused, `remainingMs` holds what's left.
@Model final class TimerItem {
    var uid: String = UUID().uuidString
    var label: String
    var durationMs: Int64
    var remainingMs: Int64
    var endsAt: Int64?
    var finished: Bool
    var createdAt: Date
    init(label: String, durationMs: Int64, remainingMs: Int64, endsAt: Int64?, finished: Bool = false, createdAt: Date = .now) {
        self.label = label; self.durationMs = durationMs; self.remainingMs = remainingMs; self.endsAt = endsAt; self.finished = finished; self.createdAt = createdAt
    }
}

/// `days` is a bit mask, Monday = bit 0 … Sunday = bit 6; 0 = rings once.
@Model final class AlarmItem {
    var uid: String = UUID().uuidString
    var hour: Int
    var minute: Int
    var days: Int
    var label: String
    var enabled: Bool
    var snoozeMinutes: Int
    init(hour: Int, minute: Int, days: Int = 0, label: String = "", enabled: Bool = true, snoozeMinutes: Int = 10) {
        self.hour = hour; self.minute = minute; self.days = days; self.label = label; self.enabled = enabled; self.snoozeMinutes = snoozeMinutes
    }
}

@Model final class PomodoroSession {
    var kind: String
    var minutes: Int
    var endedAt: Date
    init(kind: String, minutes: Int, endedAt: Date = .now) { self.kind = kind; self.minutes = minutes; self.endedAt = endedAt }
}

/// Year may be unknown (0): reminders still work, the age just isn't shown.
@Model final class Birthday {
    var uid: String = UUID().uuidString
    var name: String
    var month: Int
    var day: Int
    var year: Int
    var remind: Bool
    var daysBefore: Int
    init(name: String, month: Int, day: Int, year: Int = 0, remind: Bool = true, daysBefore: Int = 0) {
        self.name = name; self.month = month; self.day = day; self.year = year; self.remind = remind; self.daysBefore = daysBefore
    }
}

@Model final class Anniversary {
    var uid: String = UUID().uuidString
    var title: String
    /// ISO yyyy-MM-dd
    var date: String
    var remind: Bool
    var daysBefore: Int
    init(title: String, date: String, remind: Bool = true, daysBefore: Int = 0) {
        self.title = title; self.date = date; self.remind = remind; self.daysBefore = daysBefore
    }
}

@Model final class Countdown {
    var uid: String = UUID().uuidString
    var title: String
    /// ISO local date-time
    var target: String
    var pinned: Bool
    init(title: String, target: String, pinned: Bool = false) { self.title = title; self.target = target; self.pinned = pinned }
}

@Model final class CalendarEvent {
    var uid: String = UUID().uuidString
    /// ISO yyyy-MM-dd
    var date: String
    /// HH:mm, or nil for an all-day event
    var start: String?
    var end: String?
    var title: String
    var notes: String
    /// Minutes before the start to remind; nil = no reminder. All-day events remind at 09:00 that day.
    var remindBefore: Int?
    init(date: String, start: String? = nil, end: String? = nil, title: String, notes: String = "", remindBefore: Int? = nil) {
        self.date = date; self.start = start; self.end = end; self.title = title; self.notes = notes; self.remindBefore = remindBefore
    }
}

@Model final class CustomMilestone {
    var uid: String = UUID().uuidString
    var label: String
    var amount: Int
    var unit: String
    var createdAt: Date = Date()
    init(label: String, amount: Int, unit: String) { self.label = label; self.amount = amount; self.unit = unit }
}

@Model final class StreakActivity {
    var uid: String = UUID().uuidString
    var name: String
    /// ISO yyyy-MM-dd
    var createdOn: String
    /// ISO dates marked done.
    var doneDays: [String]
    init(name: String, createdOn: String, doneDays: [String] = []) { self.name = name; self.createdOn = createdOn; self.doneDays = doneDays }

    var doneSet: Set<CivilDate> { Set(doneDays.compactMap { CivilDate(iso: $0) }) }
}

enum AppSchema {
    static let models: [any PersistentModel.Type] = [
        HistoryEntry.self, WorldClockCity.self, TimerItem.self, AlarmItem.self, PomodoroSession.self, Birthday.self,
        Anniversary.self, Countdown.self, CalendarEvent.self, CustomMilestone.self, StreakActivity.self,
    ]
}

// MARK: - Preferences and small state kept in UserDefaults

enum ThemeMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

/// Single stopwatch, saved so it keeps counting while the app is closed.
struct StopwatchState: Codable, Equatable {
    var running = false
    var accumulatedMs: Int64 = 0
    var startedAt: Int64 = 0
    /// Lap split times (total elapsed at each lap).
    var splits: [Int64] = []
}

@Observable final class AppSettings {
    private let defaults: UserDefaults
    var use24HourClock: Bool { didSet { defaults.set(use24HourClock, forKey: "use24h") } }
    var theme: ThemeMode { didSet { defaults.set(theme.rawValue, forKey: "theme") } }
    private(set) var favoriteIds: [String] { didSet { defaults.set(favoriteIds, forKey: "favorites") } }
    private(set) var recentIds: [String] { didSet { defaults.set(recentIds, forKey: "recents") } }
    var stopwatch: StopwatchState { didSet { save(stopwatch, "stopwatch") } }
    var pomodoro: PomodoroRun { didSet { save(pomodoro, "pomodoro") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        use24HourClock = defaults.bool(forKey: "use24h")
        theme = ThemeMode(rawValue: defaults.string(forKey: "theme") ?? "") ?? .system
        favoriteIds = defaults.stringArray(forKey: "favorites") ?? []
        recentIds = defaults.stringArray(forKey: "recents") ?? []
        stopwatch = Self.load("stopwatch", defaults) ?? StopwatchState()
        pomodoro = Self.load("pomodoro", defaults) ?? PomodoroRun()
    }

    private func save<T: Encodable>(_ value: T, _ key: String) { defaults.set(try? JSONEncoder().encode(value), forKey: key) }
    private static func load<T: Decodable>(_ key: String, _ defaults: UserDefaults) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    func isFavorite(_ id: String) -> Bool { favoriteIds.contains(id) }
    func toggleFavorite(_ id: String) {
        if let i = favoriteIds.firstIndex(of: id) { favoriteIds.remove(at: i) } else { favoriteIds.append(id) }
    }
    func opened(_ id: String) { recentIds = Array(([id] + recentIds.filter { $0 != id }).prefix(8)) }
    func clearRecents() { recentIds = [] }
    func resetAll() {
        favoriteIds = []; recentIds = []; use24HourClock = false; theme = .system
        stopwatch = StopwatchState(); pomodoro = PomodoroRun()
    }
}
