import SwiftUI
import SwiftData
import TimeToolsCore

// MARK: - Shared pickers and checks

/// DatePicker bound to a calendar date.
struct CivilDatePicker: View {
    let label: String
    @Binding var date: CivilDate
    var body: some View {
        DatePicker(label, selection: Binding(get: { date.date() }, set: { date = CivilDate($0) }), displayedComponents: .date)
    }
}

/// DatePicker for a clock time, in 12- or 24-hour style.
struct ClockPicker: View {
    let label: String
    @Binding var time: ClockTime
    let use24h: Bool
    var body: some View {
        DatePicker(label, selection: Binding(
            get: { Calendar.current.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: Date()) ?? Date() },
            set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); time = ClockTime(c.hour ?? 0, c.minute ?? 0) }),
                   displayedComponents: .hourAndMinute)
            .environment(\.locale, Locale(identifier: use24h ? "en_GB" : "en_US"))
    }
}

/// Explains, and fixes, the one thing that stops alarms and timers from ringing: notifications being off.
struct NotificationCheck: View {
    let what: String
    @State private var allowed = true
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if !allowed {
                Section {
                    InfoBanner(text: "Notifications are off, so \(what).", tone: .error)
                    Button("Allow notifications") {
                        Task {
                            if await Notifier.shared.requestPermission() { allowed = true }
                            else if let url = URL(string: UIApplication.openNotificationSettingsURLString) { await UIApplication.shared.open(url) }
                        }
                    }
                }
            }
        }
        .task(id: phase) { allowed = await Notifier.shared.isAuthorized() }
    }
}

/// Searchable list of ~400 cities and time zones.
struct CityPicker: View {
    let title: String
    let existing: Set<String>
    let onPick: (CityZone) -> Void
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let results = Array(WorldClockMath.search(query).prefix(80))
        let now = Date()
        NavigationStack {
            List(results) { cz in
                Button {
                    onPick(cz)
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(cz.city).foregroundStyle(.primary)
                            Text(cz.zoneId.replacingOccurrences(of: "_", with: " ") + " · " + (TimeZone(identifier: cz.zoneId).map { WorldClockMath.offsetLabel($0, at: now) } ?? ""))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if existing.contains(cz.zoneId) { Text("Added").font(.footnote).foregroundStyle(.secondary) }
                    }
                }
                .disabled(existing.contains(cz.zoneId))
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search city or time zone")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

// MARK: - World Clock

struct WorldClockView: View {
    let host: ToolHost
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Query(sort: \WorldClockCity.position) private var clocks: [WorldClockCity]
    @State private var adding = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tl in
            let now = tl.date
            let home = TimeZone.current
            List {
                Section {
                    let local = WorldClockMath.localDateTime(now, home)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(local.time.formatted(use24h: settings.use24HourClock) + (settings.use24HourClock ? String(format: ":%02d", local.time.second) : ""))
                            .font(.system(size: 48, weight: .light, design: .rounded)).monospacedDigit()
                        Text(now.formatted(.dateTime.weekday(.wide).day().month(.wide)) + " · " + WorldClockMath.cityName(home.identifier) + " · " + WorldClockMath.offsetLabel(home, at: now))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
                if clocks.isEmpty {
                    ContentUnavailableView("No cities yet", systemImage: "globe", description: Text("Add cities to see their time and how far ahead or behind they are."))
                } else {
                    Section {
                        ForEach(clocks) { c in
                            if let z = TimeZone(identifier: c.zoneId) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(c.label).font(.headline)
                                        Text([WorldClockMath.dayLabel(z, home: home, at: now), WorldClockMath.difference(z, home: home, at: now), WorldClockMath.offsetLabel(z, at: now)]
                                            .filter { !$0.isEmpty }.joined(separator: " · "))
                                            .font(.footnote).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(WorldClockMath.localDateTime(now, z).time.formatted(use24h: settings.use24HourClock))
                                        .font(.title2.weight(.light)).monospacedDigit()
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .onDelete { idx in idx.map { clocks[$0] }.forEach(context.delete); try? context.save() }
                        .onMove { from, to in
                            var list = clocks
                            list.move(fromOffsets: from, toOffset: to)
                            for (i, c) in list.enumerated() { c.position = i }
                            try? context.save()
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .bottomBar) { Button { adding = true } label: { Label("Add city", systemImage: "plus") }.labelStyle(.titleAndIcon) }
            ToolbarItem(placement: .bottomBar) { EditButton() }
        }
        .sheet(isPresented: $adding) {
            CityPicker(title: "Add a city", existing: Set(clocks.map(\.zoneId))) { cz in
                context.insert(WorldClockCity(zoneId: cz.zoneId, label: cz.city, position: (clocks.map(\.position).max() ?? -1) + 1))
                try? context.save()
            }
        }
    }
}

// MARK: - Stopwatch

struct StopwatchView: View {
    let host: ToolHost
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let sw = settings.stopwatch
        TimelineView(.periodic(from: .now, by: sw.running ? 0.05 : 1)) { _ in
            let now = nowMs()
            let elapsed = TimerMath.stopwatchElapsed(running: sw.running, accumulatedMs: sw.accumulatedMs, startedAt: sw.startedAt, now: now)
            let laps = TimerMath.lapDurations(sw.splits)
            List {
                Section {
                    Text(TimerMath.format(elapsed, showTenths: true))
                        .font(.system(size: 64, weight: .light, design: .rounded)).monospacedDigit()
                        .frame(maxWidth: .infinity).padding(.vertical, 20)
                        .accessibilityLabel("Elapsed " + TimerMath.format(elapsed))
                    HStack(spacing: 12) {
                        if sw.running {
                            Button { lap(now) } label: { Label("Lap", systemImage: "flag").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
                            Button { pause(now) } label: { Label("Pause", systemImage: "pause.fill").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                        } else {
                            Button { settings.stopwatch = StopwatchState() } label: { Label("Reset", systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity) }
                                .buttonStyle(.bordered).disabled(elapsed == 0)
                            Button { start(now) } label: { Label(elapsed > 0 ? "Resume" : "Start", systemImage: "play.fill").frame(maxWidth: .infinity) }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                    .controlSize(.large)
                    .listRowBackground(Color.clear)
                } footer: { Text("Keeps counting even if you close the app.") }
                if !laps.isEmpty {
                    let fastest = laps.min(), slowest = laps.max()
                    Section {
                        ForEach(Array(laps.enumerated().reversed()), id: \.offset) { i, lap in
                            HStack {
                                Text("Lap \(i + 1)")
                                Spacer()
                                Text(TimerMath.format(lap, showTenths: true)).monospacedDigit()
                                    .foregroundStyle(laps.count > 1 && lap == fastest ? Kolam.success : (laps.count > 1 && lap == slowest ? Kolam.danger : .primary))
                                Text(TimerMath.format(sw.splits[i], showTenths: true)).monospacedDigit().font(.footnote).foregroundStyle(.secondary).frame(width: 80, alignment: .trailing)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    } header: {
                        HStack {
                            Text("Laps")
                            Spacer()
                            Button("Copy") { host.copy(laps.enumerated().map { "Lap \($0.offset + 1): \(TimerMath.format($0.element, showTenths: true))" }.joined(separator: "\n")) }
                        }
                    } footer: { Text("Green is the fastest lap, red the slowest.") }
                }
            }
        }
        .sensoryFeedback(.impact, trigger: settings.stopwatch)
    }

    private func start(_ now: Int64) { settings.stopwatch.running = true; settings.stopwatch.startedAt = now }
    private func pause(_ now: Int64) {
        let s = settings.stopwatch
        settings.stopwatch.accumulatedMs = TimerMath.stopwatchElapsed(running: true, accumulatedMs: s.accumulatedMs, startedAt: s.startedAt, now: now)
        settings.stopwatch.running = false
    }
    private func lap(_ now: Int64) {
        let s = settings.stopwatch
        settings.stopwatch.splits.append(TimerMath.stopwatchElapsed(running: s.running, accumulatedMs: s.accumulatedMs, startedAt: s.startedAt, now: now))
    }
}

// MARK: - Multi Timer

enum TimerEngine {
    /// Marks running timers whose end has passed as finished.
    @MainActor static func markFinished(context: ModelContext) {
        let now = nowMs()
        guard let running = try? context.fetch(FetchDescriptor<TimerItem>(predicate: #Predicate { $0.endsAt != nil })) else { return }
        var changed = false
        for t in running where (t.endsAt ?? .max) <= now {
            t.endsAt = nil; t.remainingMs = 0; t.finished = true; changed = true
        }
        if changed { try? context.save() }
    }

    @MainActor static func start(_ t: TimerItem) {
        let left = t.finished || t.remainingMs <= 0 ? t.durationMs : t.remainingMs
        let ends = nowMs() + left
        t.endsAt = ends; t.remainingMs = left; t.finished = false
        Notifier.shared.schedule(id: "timer-\(t.uid)", title: t.label.isEmpty ? "Timer" : t.label, body: "Time's up · \(TimerMath.format(t.durationMs))",
                                 at: Date(timeIntervalSince1970: TimeInterval(ends) / 1000), sound: .defaultRingtone, timeSensitive: true)
    }

    @MainActor static func pause(_ t: TimerItem) {
        Notifier.shared.cancel(["timer-\(t.uid)"])
        t.remainingMs = TimerMath.remaining(endsAt: t.endsAt, remainingMs: t.remainingMs, now: nowMs())
        t.endsAt = nil
    }

    @MainActor static func reset(_ t: TimerItem) {
        Notifier.shared.cancel(["timer-\(t.uid)"])
        t.endsAt = nil; t.remainingMs = t.durationMs; t.finished = false
    }
}

private let timerPresets = [1, 3, 5, 10, 15, 25, 30, 45, 60]

struct TimersView: View {
    let host: ToolHost
    @Environment(\.modelContext) private var context
    @Query(sort: \TimerItem.createdAt) private var timers: [TimerItem]
    @State private var adding = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            let now = nowMs()
            List {
                NotificationCheck(what: "you won't hear when time is up")
                if timers.isEmpty {
                    ContentUnavailableView("No timers", systemImage: "timer", description: Text("Run several timers at once — cooking, laundry, study breaks — each with its own label."))
                }
                ForEach(timers) { t in
                    let left = TimerMath.remaining(endsAt: t.endsAt, remainingMs: t.remainingMs, now: now)
                    let running = t.endsAt != nil && left > 0
                    let done = t.finished || (t.endsAt != nil && left == 0)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.label.isEmpty ? "Timer" : t.label).font(.headline)
                                Text(done ? "Done" : TimerMath.format(left))
                                    .font(.system(size: 34, weight: .light, design: .rounded)).monospacedDigit()
                                    .foregroundStyle(done ? Kolam.success : .primary)
                                Text("of \(TimerMath.format(t.durationMs))").font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { if running { TimerEngine.pause(t) } else { TimerEngine.start(t) }; try? context.save() } label: {
                                Image(systemName: running ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 40))
                            }
                            .buttonStyle(.plain).foregroundStyle(Color.accentColor)
                            .accessibilityLabel(running ? "Pause \(t.label)" : (t.finished ? "Restart \(t.label)" : "Start \(t.label)"))
                            Button { TimerEngine.reset(t); try? context.save() } label: { Image(systemName: "arrow.counterclockwise.circle").font(.system(size: 32)) }
                                .buttonStyle(.plain).foregroundStyle(.secondary)
                                .accessibilityLabel("Reset \(t.label)")
                        }
                        ProgressView(value: t.durationMs == 0 ? 0 : 1 - Double(left) / Double(t.durationMs))
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { idx in
                    for i in idx { let t = timers[i]; Notifier.shared.cancel(["timer-\(t.uid)"]); context.delete(t) }
                    try? context.save()
                }
            }
        }
        .toolbar { ToolbarItem(placement: .bottomBar) { Button { adding = true } label: { Label("New timer", systemImage: "plus") }.labelStyle(.titleAndIcon) } }
        .sheet(isPresented: $adding) { NewTimerSheet { label, ms, start in add(label, ms, start) } }
    }

    private func add(_ label: String, _ ms: Int64, _ start: Bool) {
        let t = TimerItem(label: label.trimmingCharacters(in: .whitespaces), durationMs: ms, remainingMs: ms, endsAt: nil)
        context.insert(t)
        if start { TimerEngine.start(t) }
        try? context.save()
        Task { await Notifier.shared.requestPermission() }
    }
}

private struct NewTimerSheet: View {
    let onSave: (String, Int64, Bool) -> Void
    @State private var label = ""
    @State private var h = 0
    @State private var m = 5
    @State private var s = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let ms = Int64((h * 3600 + m * 60 + s) * 1000)
        let valid = ms >= 1000 && ms <= 24 * 3_600_000
        NavigationStack {
            Form {
                TextField("Label (e.g. Rice, Laundry)", text: $label).onChange(of: label) { label = String(label.prefix(40)) }
                Section("Quick") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(timerPresets, id: \.self) { p in
                                Button("\(p) min") { h = p / 60; m = p % 60; s = 0 }.buttonStyle(.bordered)
                            }
                        }
                    }
                }
                Section("Duration") {
                    HStack(spacing: 0) {
                        Picker("Hours", selection: $h) { ForEach(0...24, id: \.self) { Text("\($0) h") } }.pickerStyle(.wheel)
                        Picker("Minutes", selection: $m) { ForEach(0...59, id: \.self) { Text("\($0) min") } }.pickerStyle(.wheel)
                        Picker("Seconds", selection: $s) { ForEach(0...59, id: \.self) { Text("\($0) s") } }.pickerStyle(.wheel)
                    }
                    .frame(height: 150)
                    if ms > 24 * 3_600_000 { InfoBanner(text: "Timers can be up to 24 hours.", tone: .error) }
                }
                Section {
                    Button("Start timer") { onSave(label, ms, true); dismiss() }.disabled(!valid)
                    Button("Save without starting") { onSave(label, ms, false); dismiss() }.disabled(!valid)
                }
            }
            .navigationTitle("New timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.large])
    }
}

// MARK: - Alarms

struct AlarmsView: View {
    let host: ToolHost
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Query(sort: [SortDescriptor(\AlarmItem.hour), SortDescriptor(\AlarmItem.minute)]) private var alarms: [AlarmItem]
    @State private var editing: AlarmItem?
    @State private var creating = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            let now = CivilDateTime.now()
            List {
                NotificationCheck(what: "alarms can't ring")
                if alarms.isEmpty {
                    ContentUnavailableView("No alarms", systemImage: "alarm", description: Text("Set one-time or repeating alarms with a label and snooze length."))
                }
                ForEach(alarms) { a in
                    let next = a.enabled ? AlarmMath.next(hour: a.hour, minute: a.minute, mask: a.days, now: now) : nil
                    HStack {
                        Button { editing = a } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ClockTime(a.hour, a.minute).formatted(use24h: settings.use24HourClock))
                                    .font(.system(size: 40, weight: .light, design: .rounded)).monospacedDigit()
                                    .foregroundStyle(a.enabled ? .primary : .secondary)
                                Text([a.label, AlarmMath.describeDays(a.days), next.map { "in " + AlarmMath.untilText(from: now, to: $0) } ?? ""]
                                    .filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Toggle("Alarm \(ClockTime(a.hour, a.minute).formatted(use24h: settings.use24HourClock)) on", isOn: Binding(get: { a.enabled }, set: { on in
                            a.enabled = on
                            try? context.save()
                            schedule(a)
                        }))
                        .labelsHidden()
                    }
                }
                .onDelete { idx in
                    for i in idx {
                        let a = alarms[i]
                        Task { await Notifier.shared.cancel(prefix: "alarm-\(a.uid)") }
                        Notifier.shared.cancel(["snooze-\(a.uid)"])
                        context.delete(a)
                    }
                    try? context.save()
                }
                Section {} footer: {
                    Text("Alarms ring as notifications with your ringtone and a Snooze button. Like any notification, they follow the Ring/Silent switch and Focus, so keep the ringer on overnight.")
                }
            }
        }
        .toolbar { ToolbarItem(placement: .bottomBar) { Button { creating = true } label: { Label("New alarm", systemImage: "plus") }.labelStyle(.titleAndIcon) } }
        .sheet(item: $editing) { a in AlarmEditor(alarm: a, use24h: settings.use24HourClock) { save($0) } onDelete: { delete($0) } }
        .sheet(isPresented: $creating) { AlarmEditor(alarm: nil, use24h: settings.use24HourClock) { save($0) } onDelete: { _ in } }
    }

    private func save(_ draft: AlarmDraft) {
        let a: AlarmItem
        if let existing = draft.existing { a = existing } else { a = AlarmItem(hour: 7, minute: 0); context.insert(a) }
        a.hour = draft.time.hour; a.minute = draft.time.minute; a.days = AlarmMath.maskOf(draft.days)
        a.label = draft.label.trimmingCharacters(in: .whitespaces); a.snoozeMinutes = draft.snooze; a.enabled = true
        try? context.save()
        schedule(a)
    }

    private func delete(_ a: AlarmItem) {
        Task { await Notifier.shared.cancel(prefix: "alarm-\(a.uid)") }
        context.delete(a)
        try? context.save()
    }

    private func schedule(_ a: AlarmItem) {
        Task {
            await Notifier.shared.requestPermission()
            if let at = await Notifier.shared.schedule(alarm: a) { host.show("Alarm in " + AlarmMath.untilText(from: .now(), to: at)) }
        }
    }
}

struct AlarmDraft {
    var existing: AlarmItem?
    var time: ClockTime
    var days: Set<Int>
    var label: String
    var snooze: Int
}

private struct AlarmEditor: View {
    let alarm: AlarmItem?
    let use24h: Bool
    let onSave: (AlarmDraft) -> Void
    let onDelete: (AlarmItem) -> Void
    @State private var draft: AlarmDraft
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    init(alarm: AlarmItem?, use24h: Bool, onSave: @escaping (AlarmDraft) -> Void, onDelete: @escaping (AlarmItem) -> Void) {
        self.alarm = alarm; self.use24h = use24h; self.onSave = onSave; self.onDelete = onDelete
        _draft = State(initialValue: AlarmDraft(existing: alarm, time: ClockTime(alarm?.hour ?? 7, alarm?.minute ?? 0),
                                                days: AlarmMath.daysOf(alarm?.days ?? 0), label: alarm?.label ?? "", snooze: alarm?.snoozeMinutes ?? 10))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Time", selection: Binding(
                        get: { Calendar.current.date(bySettingHour: draft.time.hour, minute: draft.time.minute, second: 0, of: Date()) ?? Date() },
                        set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); draft.time = ClockTime(c.hour ?? 0, c.minute ?? 0) }),
                               displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity)
                        .environment(\.locale, Locale(identifier: use24h ? "en_GB" : "en_US"))
                }
                Section {
                    HStack(spacing: 6) {
                        ForEach(1...7, id: \.self) { d in
                            let on = draft.days.contains(d)
                            Button {
                                if on { draft.days.remove(d) } else { draft.days.insert(d) }
                            } label: {
                                Text(String(AlarmMath.shortDayNames[d - 1].prefix(1)))
                                    .font(.subheadline.weight(.semibold))
                                    .frame(width: 36, height: 36)
                                    .foregroundStyle(on ? Color.white : Color.primary)
                                    .background(on ? Color.accentColor : Color(.tertiarySystemFill), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(AlarmMath.shortDayNames[d - 1])
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .frame(maxWidth: .infinity)
                } header: { Text("Repeat") } footer: { Text(draft.days.isEmpty ? "Rings once" : AlarmMath.describeDays(AlarmMath.maskOf(draft.days))) }
                Section {
                    TextField("Label (optional)", text: $draft.label)
                    Picker("Snooze", selection: $draft.snooze) { ForEach([5, 10, 15, 20, 30], id: \.self) { Text("\($0) min").tag($0) } }
                }
                if let alarm {
                    Section { Button("Delete alarm", role: .destructive) { confirmDelete = true } }
                        .confirmationDialog("Delete alarm?", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) { onDelete(alarm); dismiss() }
                        } message: { Text("It won't ring again.") }
                }
            }
            .navigationTitle(alarm == nil ? "New alarm" : "Edit alarm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(draft); dismiss() } }
            }
        }
    }
}

// MARK: - Pomodoro

enum PomodoroEngine {
    /// Records a phase that ended while the app wasn't looking and moves on, as Android's alarm receiver did.
    @MainActor static func catchUp(settings: AppSettings, context: ModelContext) {
        var r = settings.pomodoro
        let now = nowMs()
        var changed = false
        while let ends = r.endsAt, ends <= now {
            context.insert(PomodoroSession(kind: r.phase.rawValue, minutes: r.minutes(for: r.phase), endedAt: Date(timeIntervalSince1970: TimeInterval(ends) / 1000)))
            r = r.advanced(now: ends)
            changed = true
        }
        guard changed else { return }
        try? context.save()
        settings.pomodoro = r
        if let ends = r.endsAt { schedule(r, ends) }
    }

    @MainActor static func schedule(_ r: PomodoroRun, _ ends: Int64) {
        let next = PomodoroMath.nextPhase(r.phase, completedWorkSessions: r.completedWork + (r.phase == .work ? 1 : 0), longEvery: r.longEvery)
        Notifier.shared.schedule(id: "pomodoro", title: r.phase == .work ? "Focus session done" : "Break's over",
                                 body: "Next: \(next.label) (\(r.minutes(for: next)) min)" + (r.autoStart ? "" : " — open Pomodoro to start"),
                                 at: Date(timeIntervalSince1970: TimeInterval(ends) / 1000), timeSensitive: true)
    }
}

struct PomodoroView: View {
    let host: ToolHost
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Query(sort: \PomodoroSession.endedAt, order: .reverse) private var sessions: [PomodoroSession]
    @State private var editing = false
    @State private var confirmClear = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let r = settings.pomodoro
            let total = Int64(r.minutes(for: r.phase)) * 60_000
            let left = r.endsAt.map { max($0 - nowMs(), 0) } ?? r.remainingMs ?? total
            let running = r.endsAt != nil
            let calendar = Calendar.current
            let todayWork = sessions.filter { $0.kind == PomodoroPhase.work.rawValue && calendar.isDateInToday($0.endedAt) }
            List {
                NotificationCheck(what: "you won't hear when a session ends")
                Section {
                    ZStack {
                        Circle().stroke(Color(.tertiarySystemFill), lineWidth: 12)
                        Circle().trim(from: 0, to: total == 0 ? 0 : 1 - Double(left) / Double(total))
                            .stroke(r.phase == .work ? Color.accentColor : Kolam.success, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 4) {
                            Text(r.phase.label).font(.headline).foregroundStyle(.secondary)
                            Text(TimerMath.format(left)).font(.system(size: 52, weight: .light, design: .rounded)).monospacedDigit()
                            Text("Session \(r.completedWork % r.longEvery + (r.phase == .work ? 1 : 0)) of \(r.longEvery)").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 250, height: 250).frame(maxWidth: .infinity).padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                    HStack(spacing: 10) {
                        Button { reset() } label: { Label("Reset", systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
                        if running {
                            Button { pause() } label: { Label("Pause", systemImage: "pause.fill").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                        } else {
                            Button { start() } label: { Label(r.remainingMs != nil && r.remainingMs != total ? "Resume" : "Start", systemImage: "play.fill").frame(maxWidth: .infinity) }
                                .buttonStyle(.borderedProminent)
                        }
                        Button { skip() } label: { Label("Skip", systemImage: "forward.end").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
                    }
                    .controlSize(.large)
                    .listRowBackground(Color.clear)
                }
                Section {
                    LabeledContent("Today", value: "\(plural(todayWork.count, "focus session")) · \(todayWork.reduce(0) { $0 + $1.minutes }) min")
                    Button("Change durations") { editing = true }
                } footer: {
                    Text("\(r.workMin) min focus · \(r.shortMin) min short break · \(r.longMin) min long break every \(r.longEvery)" + (r.autoStart ? " · auto-start" : ""))
                }
                let byDay = Dictionary(grouping: sessions.filter { $0.kind == PomodoroPhase.work.rawValue }) { calendar.startOfDay(for: $0.endedAt) }
                if !byDay.isEmpty {
                    Section {
                        ForEach(byDay.keys.sorted(by: >).prefix(14), id: \.self) { day in
                            let list = byDay[day]!
                            LabeledContent(day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)),
                                           value: "\(list.count) × focus · \(list.reduce(0) { $0 + $1.minutes }) min")
                        }
                    } header: {
                        HStack { Text("History"); Spacer(); Button("Clear") { confirmClear = true } }
                    }
                }
            }
        }
        .sheet(isPresented: $editing) { PomodoroSettingsSheet(run: settings.pomodoro) { apply($0) } }
        .confirmationDialog("Clear Pomodoro history?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear", role: .destructive) { try? context.delete(model: PomodoroSession.self); try? context.save() }
        } message: { Text("All recorded sessions are deleted.") }
    }

    private func start() {
        var r = settings.pomodoro
        let left = r.remainingMs ?? Int64(r.minutes(for: r.phase)) * 60_000
        let ends = nowMs() + left
        r.endsAt = ends; r.remainingMs = nil
        settings.pomodoro = r
        PomodoroEngine.schedule(r, ends)
        Task { await Notifier.shared.requestPermission() }
    }

    private func pause() {
        guard let ends = settings.pomodoro.endsAt else { return }
        Notifier.shared.cancel(["pomodoro"])
        settings.pomodoro.remainingMs = max(ends - nowMs(), 0)
        settings.pomodoro.endsAt = nil
    }

    /// Ends the current phase now without recording it.
    private func skip() {
        Notifier.shared.cancel(["pomodoro"])
        var r = settings.pomodoro
        r.autoStart = false
        var next = r.advanced(now: nowMs())
        next.autoStart = settings.pomodoro.autoStart
        settings.pomodoro = next
    }

    private func reset() {
        Notifier.shared.cancel(["pomodoro"])
        let old = settings.pomodoro
        var r = PomodoroRun()
        r.workMin = old.workMin; r.shortMin = old.shortMin; r.longMin = old.longMin; r.longEvery = old.longEvery; r.autoStart = old.autoStart
        settings.pomodoro = r
    }

    private func apply(_ changed: PomodoroRun) {
        var r = changed
        // A phase that hasn't started picks up the new length straight away.
        if r.endsAt == nil { r.remainingMs = Int64(r.minutes(for: r.phase)) * 60_000 }
        settings.pomodoro = r
    }
}

private struct PomodoroSettingsSheet: View {
    @State var run: PomodoroRun
    let onSave: (PomodoroRun) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Stepper("Focus: \(run.workMin) min", value: $run.workMin, in: 5...90, step: 5)
                Stepper("Short break: \(run.shortMin) min", value: $run.shortMin, in: 1...30)
                Stepper("Long break: \(run.longMin) min", value: $run.longMin, in: 5...60, step: 5)
                Stepper("Long break after every \(run.longEvery) focus sessions", value: $run.longEvery, in: 2...8)
                Toggle("Start the next phase automatically", isOn: $run.autoStart)
            }
            .navigationTitle("Pomodoro durations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(run); dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
