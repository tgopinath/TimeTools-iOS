import WidgetKit
import SwiftUI
import AppIntents

/// What the widget counts down to. Set in the widget's own settings (touch and hold the widget, then Edit Widget),
/// so it needs no data shared with the app.
struct CountdownIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Countdown"
    static var description = IntentDescription("Days and hours to an event.")

    @Parameter(title: "Event", default: "My event")
    var event: String

    @Parameter(title: "Date", kind: .dateTime)
    var date: Date?
}

struct CountdownEntry: TimelineEntry {
    let date: Date
    let event: String
    let target: Date
}

struct CountdownProvider: AppIntentTimelineProvider {
    private func target(_ c: CountdownIntent) -> Date {
        c.date ?? Calendar.current.date(byAdding: .day, value: 30, to: Calendar.current.startOfDay(for: Date()))!
    }

    func placeholder(in context: Context) -> CountdownEntry {
        CountdownEntry(date: .now, event: "Holiday", target: Calendar.current.date(byAdding: .day, value: 12, to: .now)!)
    }

    func snapshot(for configuration: CountdownIntent, in context: Context) async -> CountdownEntry {
        CountdownEntry(date: .now, event: configuration.event, target: target(configuration))
    }

    /// One entry per hour for a day, so the days and hours stay right (Android updated its widget hourly too).
    func timeline(for configuration: CountdownIntent, in context: Context) async -> Timeline<CountdownEntry> {
        let now = Date()
        let start = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
        let entries = (0..<24).map { h in
            CountdownEntry(date: h == 0 ? now : start.addingTimeInterval(TimeInterval(h * 3600)), event: configuration.event, target: target(configuration))
        }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

struct CountdownWidgetView: View {
    let entry: CountdownEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let seconds = Int(entry.target.timeIntervalSince(entry.date))
        let a = abs(seconds)
        let days = a / 86_400, hours = a % 86_400 / 3600
        let passed = seconds < 0
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: entry.event).font(.headline).lineLimit(2)
            Spacer(minLength: 0)
            if passed {
                Text("\(days) day\(days == 1 ? "" : "s") ago").font(.title2.weight(.semibold)).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(days)").font(.system(size: family == .systemSmall ? 44 : 52, weight: .bold, design: .rounded)).monospacedDigit()
                    Text(days == 1 ? "day" : "days").font(.headline).foregroundStyle(.secondary)
                }
                Text("\(hours) h to go").font(.subheadline).foregroundStyle(.secondary)
            }
            Text(entry.target.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { Color("WidgetBackground") }
        .accessibilityElement(children: .combine)
    }
}

@main
struct CountdownWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Countdown", intent: CountdownIntent.self, provider: CountdownProvider()) { entry in
            CountdownWidgetView(entry: entry)
        }
        .configurationDisplayName("Countdown")
        .description("Days and hours to an event. Touch and hold, then Edit Widget to set it.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
