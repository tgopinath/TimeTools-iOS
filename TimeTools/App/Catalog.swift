import SwiftUI

struct ToolCategory: Hashable, Identifiable {
    let id: String
    let title: String
}

struct ToolDefinition: Hashable, Identifiable {
    let id: String
    let title: String
    let description: String
    let category: ToolCategory
    /// SF Symbol
    let icon: String
    var keywords: [String] = []
    var featured = false

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return true }
        return tr(title).lowercased().contains(q) || tr(description).lowercased().contains(q) || title.lowercased().contains(q) || description.lowercased().contains(q) || keywords.contains { $0.contains(q) }
    }
}

/// Time Tools catalogue: the same 15 tools, categories and search keywords as the Android app.
enum Catalog {
    static let clocks = ToolCategory(id: "clocks", title: "Clocks & timers")
    static let dates = ToolCategory(id: "dates", title: "Dates")
    static let plan = ToolCategory(id: "plan", title: "Planners")
    static let categories = [clocks, dates, plan]

    static let all: [ToolDefinition] = [
        ToolDefinition(id: "worldclock", title: "World Clock", description: "Time in cities around the world", category: clocks, icon: "globe",
                       keywords: ["time zone", "timezone", "city", "international", "gmt", "utc"], featured: true),
        ToolDefinition(id: "stopwatch", title: "Stopwatch", description: "Stopwatch with laps that keeps running in the background", category: clocks, icon: "stopwatch",
                       keywords: ["lap", "split", "running", "chronometer"]),
        ToolDefinition(id: "timers", title: "Multi Timer", description: "Several labelled timers at once", category: clocks, icon: "timer",
                       keywords: ["timer", "countdown", "cooking", "kitchen", "laundry"]),
        ToolDefinition(id: "alarms", title: "Alarms", description: "One-time and repeating alarms with snooze", category: clocks, icon: "alarm",
                       keywords: ["alarm", "wake up", "morning", "snooze", "clock"], featured: true),
        ToolDefinition(id: "pomodoro", title: "Pomodoro Timer", description: "Focus sessions and breaks with history", category: clocks, icon: "leaf",
                       keywords: ["focus", "study", "productivity", "work", "break", "tomato"]),
        ToolDefinition(id: "birthdays", title: "Birthday Reminder", description: "Upcoming birthdays, ages and reminders", category: dates, icon: "birthday.cake",
                       keywords: ["birthday", "bday", "dob", "age", "wish"], featured: true),
        ToolDefinition(id: "anniversaries", title: "Anniversary Reminder", description: "Yearly events with countdowns and reminders", category: dates, icon: "party.popper",
                       keywords: ["anniversary", "wedding", "yearly", "special day"]),
        ToolDefinition(id: "countdowns", title: "Countdowns", description: "Days and hours to your events, with a home-screen widget", category: dates, icon: "hourglass",
                       keywords: ["countdown", "days left", "widget", "trip", "exam", "festival"]),
        ToolDefinition(id: "calendar", title: "Calendar Planner", description: "Monthly calendar with events and reminders", category: dates, icon: "calendar",
                       keywords: ["calendar", "event", "schedule", "appointment", "month"]),
        ToolDefinition(id: "milestones", title: "Age Milestones", description: "Days, weeks and seconds lived, and upcoming milestones", category: dates, icon: "trophy",
                       keywords: ["age", "days lived", "10000 days", "billion seconds", "milestone"]),
        ToolDefinition(id: "streaks", title: "Daily Streak Counter", description: "Keep a daily streak going and see your history", category: dates, icon: "flame",
                       keywords: ["streak", "daily", "habit", "chain", "consistency"]),
        ToolDefinition(id: "workhours", title: "Work Hours Calculator", description: "Hours worked, breaks and overtime", category: plan, icon: "briefcase",
                       keywords: ["timesheet", "shift", "overtime", "hours worked", "office"]),
        ToolDefinition(id: "sleep", title: "Sleep Time Calculator", description: "Bedtimes and wake-up times based on sleep cycles", category: plan, icon: "bed.double",
                       keywords: ["sleep", "bedtime", "wake", "rest", "cycle"]),
        ToolDefinition(id: "travel", title: "Travel Time Calculator", description: "Journey time, arrival and cost from distance and speed", category: plan, icon: "car",
                       keywords: ["travel", "trip", "journey", "drive", "eta", "arrival", "distance"]),
        ToolDefinition(id: "meeting", title: "Meeting Planner", description: "Find a meeting time across time zones", category: plan, icon: "person.3",
                       keywords: ["meeting", "time zone", "schedule", "call", "remote", "international"]),
    ]

    static func tool(_ id: String) -> ToolDefinition? { all.first { $0.id == id } }

    @MainActor @ViewBuilder
    static func content(for tool: ToolDefinition, host: ToolHost) -> some View {
        switch tool.id {
        case "worldclock": WorldClockView(host: host)
        case "stopwatch": StopwatchView(host: host)
        case "timers": TimersView(host: host)
        case "alarms": AlarmsView(host: host)
        case "pomodoro": PomodoroView(host: host)
        case "birthdays": BirthdaysView(host: host)
        case "anniversaries": AnniversariesView(host: host)
        case "countdowns": CountdownsView(host: host)
        case "calendar": CalendarPlannerView(host: host)
        case "milestones": MilestonesView(host: host)
        case "streaks": StreaksView(host: host)
        case "workhours": WorkHoursView(host: host)
        case "sleep": SleepView(host: host)
        case "travel": TravelView(host: host)
        case "meeting": MeetingView(host: host)
        default: ContentUnavailableView("Tool not found", systemImage: "questionmark.circle")
        }
    }
}
