import SwiftUI
import SwiftData
import WidgetKit
import TimeToolsCore

private var monthNames: [String] { Lang.months }

/// "Remind me" toggle plus "how many days before"; asks for notification permission when switched on.
private struct ReminderControls: View {
    @Binding var remind: Bool
    @Binding var daysBefore: Int
    var body: some View {
        Section {
            Toggle(isOn: $remind) {
                VStack(alignment: .leading) { Text("Remind me"); Text("At 9:00 am").font(.footnote).foregroundStyle(.secondary) }
            }
            .onChange(of: remind) { _, on in if on { Task { await Notifier.shared.requestPermission() } } }
            if remind {
                Picker("When", selection: $daysBefore) {
                    ForEach([0, 1, 3, 7], id: \.self) { Text($0 == 0 ? "On the day" : "\(plural($0, "day")) before").tag($0) }
                }
            }
        }
    }
}

/// Monday-first month grid. `marked` days are filled; `dotted` days get a dot; `selected` is highlighted.
/// Future days are disabled unless `allowFuture`.
struct MonthGrid: View {
    let month: CivilDate
    var marked: Set<CivilDate> = []
    var dotted: Set<CivilDate> = []
    var selected: CivilDate? = nil
    var allowFuture = false
    let onDay: (CivilDate) -> Void

    var body: some View {
        let first = month.startOfMonth
        let lead = first.isoWeekday - 1
        let cells: [CivilDate?] = Array(repeating: nil, count: lead) + (0..<first.lengthOfMonth).map { first.plusDays($0) }
        let today = CivilDate.today()
        VStack(spacing: 6) {
            HStack {
                ForEach(1...7, id: \.self) { Text(verbatim: Lang.weekday($0, letter: true)).font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, d in
                    if let d {
                        let done = marked.contains(d)
                        let disabled = !allowFuture && d > today
                        let sel = d == selected
                        Button { onDay(d) } label: {
                            ZStack(alignment: .bottom) {
                                Text("\(d.day)")
                                    .font(.subheadline.weight(d == today ? .bold : .regular))
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .foregroundStyle(done ? Color.white : (disabled ? Color.secondary.opacity(0.4) : (d == today ? Color.accentColor : Color.primary)))
                                    .background(done ? Kolam.success : (sel ? Color.accentColor.opacity(0.18) : Color.clear), in: Circle())
                                if dotted.contains(d) {
                                    Circle().fill(done ? Color.white : Color.accentColor).frame(width: 5, height: 5).padding(.bottom, 3)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(disabled)
                        .accessibilityLabel(formatLongDay(d) + (done ? ", done" : "") + (dotted.contains(d) ? ", has events" : ""))
                        .accessibilityAddTraits(sel ? .isSelected : [])
                    } else {
                        Color.clear.frame(height: 36)
                    }
                }
            }
        }
    }
}

private struct MonthHeader: View {
    @Binding var month: CivilDate
    var canGoForward = true
    var body: some View {
        HStack {
            Button { month = month.plusMonths(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous month")
            Spacer()
            Text(month.date().formatted(.dateTime.month(.wide).year())).font(.headline)
            Spacer()
            Button { month = month.plusMonths(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Next month").disabled(!canGoForward)
        }
        .buttonStyle(.borderless)
    }
}

// MARK: - Birthdays

struct BirthdaysView: View {
    let host: ToolHost
    @Environment(\.modelContext) private var context
    @Query(sort: \Birthday.name) private var list: [Birthday]
    @State private var editing: Birthday?
    @State private var creating = false

    var body: some View {
        let today = CivilDate.today()
        let sorted = list.map { ($0, DateMath.nextOccurrence(month: $0.month, day: $0.day, today: today)) }.sorted { $0.1 < $1.1 }
        List {
            if sorted.isEmpty {
                ContentUnavailableView("No birthdays yet", systemImage: "birthday.cake", description: Text("Add family and friends and get a reminder on the day — or a few days before."))
            }
            ForEach(sorted, id: \.0.uid) { b, next in
                let days = DateMath.daysUntil(next, today: today)
                let age = DateMath.yearsOn(startYear: b.year, next: next)
                Button { editing = b } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: b.name).font(.headline).foregroundStyle(.primary)
                            Text(formatShortDay(next) + (age.map { " · turns \($0)" } ?? "") + (b.remind ? " · 🔔" : ""))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(DateMath.daysText(days)).font(.subheadline.weight(.semibold)).foregroundStyle(days <= 7 ? Color.accentColor : .secondary)
                    }
                }
                .listRowBackground(days == 0 ? Color.accentColor.opacity(0.12) : nil)
            }
            .onDelete { idx in idx.map { sorted[$0].0 }.forEach(delete) }
        }
        .toolbar { ToolbarItem(placement: .bottomBar) { Button { creating = true } label: { Label("Add birthday", systemImage: "plus") }.labelStyle(.titleAndIcon) } }
        .sheet(item: $editing) { b in BirthdayEditor(birthday: b, onSave: save, onDelete: delete) }
        .sheet(isPresented: $creating) { BirthdayEditor(birthday: nil, onSave: save, onDelete: delete) }
    }

    private func save(_ draft: BirthdayDraft) {
        let b = draft.existing ?? { let n = Birthday(name: "", month: 1, day: 1); context.insert(n); return n }()
        b.name = draft.name.trimmingCharacters(in: .whitespaces); b.month = draft.month; b.day = draft.day; b.year = draft.year ?? 0
        b.remind = draft.remind; b.daysBefore = draft.daysBefore
        try? context.save()
        Notifier.shared.sync(reminder: b.remind ? Reminders.birthday(id: b.uid, name: b.name, month: b.month, day: b.day, year: b.year, daysBefore: b.daysBefore, today: .today()) : nil,
                             key: "bday-\(b.uid)")
    }

    private func delete(_ b: Birthday) {
        Notifier.shared.cancel(["bday-\(b.uid)"])
        context.delete(b)
        try? context.save()
    }
}

struct BirthdayDraft {
    var existing: Birthday?
    var name: String, month: Int, day: Int, year: Int?, remind: Bool, daysBefore: Int
}

private struct BirthdayEditor: View {
    let birthday: Birthday?
    let onSave: (BirthdayDraft) -> Void
    let onDelete: (Birthday) -> Void
    @State private var name: String
    @State private var month: Int
    @State private var day: String
    @State private var year: String
    @State private var remind: Bool
    @State private var daysBefore: Int
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    init(birthday: Birthday?, onSave: @escaping (BirthdayDraft) -> Void, onDelete: @escaping (Birthday) -> Void) {
        self.birthday = birthday; self.onSave = onSave; self.onDelete = onDelete
        let today = CivilDate.today()
        _name = State(initialValue: birthday?.name ?? "")
        _month = State(initialValue: birthday?.month ?? today.month)
        _day = State(initialValue: String(birthday?.day ?? today.day))
        _year = State(initialValue: (birthday?.year ?? 0) > 0 ? String(birthday!.year) : "")
        _remind = State(initialValue: birthday?.remind ?? true)
        _daysBefore = State(initialValue: birthday?.daysBefore ?? 0)
    }

    var body: some View {
        let today = CivilDate.today()
        let maxDay = month == 2 ? 29 : CivilDate.daysIn(2001, month)
        let d = Int(day), y = Int(year)
        let dayErr: String? = (d == nil || !(1...maxDay).contains(d!)) ? "Day must be 1–\(maxDay)" :
            ((y != nil && !CivilDate.isLeap(y!) && month == 2 && d == 29) ? "\(y!) isn't a leap year" : nil)
        let yearErr: String? = (!year.isEmpty && (y == nil || y! < 1900 || y! > today.year)) ? "Year must be 1900–\(today.year)" : nil
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name).textContentType(.name)
                    Picker("Month", selection: $month) { ForEach(1...12, id: \.self) { Text(monthNames[$0 - 1]).tag($0) } }
                    NumberField(label: "Day", text: $day, error: dayErr, allowDecimal: false)
                    NumberField(label: "Year (optional)", text: $year, error: yearErr, allowDecimal: false)
                }
                ReminderControls(remind: $remind, daysBefore: $daysBefore)
                if let birthday {
                    Section { Button("Delete", role: .destructive) { confirmDelete = true } }
                        .confirmationDialog("Delete \(birthday.name)'s birthday?", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) { onDelete(birthday); dismiss() }
                        } message: { Text("Its reminder is cancelled too.") }
                }
            }
            .navigationTitle(birthday == nil ? "Add birthday" : "Edit birthday")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(BirthdayDraft(existing: birthday, name: name, month: month, day: d!, year: y, remind: remind, daysBefore: daysBefore))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || dayErr != nil || yearErr != nil)
                }
            }
        }
    }
}

// MARK: - Anniversaries

struct AnniversariesView: View {
    let host: ToolHost
    @Environment(\.modelContext) private var context
    @Query(sort: \Anniversary.title) private var list: [Anniversary]
    @State private var editing: Anniversary?
    @State private var creating = false

    var body: some View {
        let today = CivilDate.today()
        let sorted: [(Anniversary, CivilDate, CivilDate)] = list.compactMap { a in
            guard let d = CivilDate(iso: a.date) else { return nil }
            return (a, d, DateMath.nextOccurrence(month: d.month, day: d.day, today: today))
        }.sorted { $0.2 < $1.2 }
        List {
            if sorted.isEmpty {
                ContentUnavailableView("No anniversaries yet", systemImage: "party.popper", description: Text("Weddings, work anniversaries, special days — remembered every year."))
            }
            ForEach(sorted, id: \.0.uid) { a, start, next in
                let years = next.year - start.year
                let days = DateMath.daysUntil(next, today: today)
                Button { editing = a } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: a.title).font(.headline).foregroundStyle(.primary)
                            Text("Since \(formatDate(start))" + (years > 0 ? " · \(plural(years, "year")) on \(next.date().formatted(.dateTime.day().month(.abbreviated)))" : "") + (a.remind ? " · 🔔" : ""))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(DateMath.daysText(days)).font(.subheadline.weight(.semibold)).foregroundStyle(days <= 7 ? Color.accentColor : .secondary)
                    }
                }
            }
            .onDelete { idx in idx.map { sorted[$0].0 }.forEach(delete) }
        }
        .toolbar { ToolbarItem(placement: .bottomBar) { Button { creating = true } label: { Label("Add event", systemImage: "plus") }.labelStyle(.titleAndIcon) } }
        .sheet(item: $editing) { a in AnniversaryEditor(item: a, onSave: save, onDelete: delete) }
        .sheet(isPresented: $creating) { AnniversaryEditor(item: nil, onSave: save, onDelete: delete) }
    }

    private func save(_ existing: Anniversary?, _ title: String, _ date: CivilDate, _ remind: Bool, _ before: Int) {
        let a = existing ?? { let n = Anniversary(title: "", date: date.description); context.insert(n); return n }()
        a.title = title.trimmingCharacters(in: .whitespaces); a.date = date.description; a.remind = remind; a.daysBefore = before
        try? context.save()
        Notifier.shared.sync(reminder: remind ? Reminders.anniversary(id: a.uid, title: a.title, date: date, daysBefore: before, today: .today()) : nil, key: "anniv-\(a.uid)")
    }

    private func delete(_ a: Anniversary) {
        Notifier.shared.cancel(["anniv-\(a.uid)"])
        context.delete(a)
        try? context.save()
    }
}

private struct AnniversaryEditor: View {
    let item: Anniversary?
    let onSave: (Anniversary?, String, CivilDate, Bool, Int) -> Void
    let onDelete: (Anniversary) -> Void
    @State private var title: String
    @State private var date: CivilDate
    @State private var remind: Bool
    @State private var daysBefore: Int
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    init(item: Anniversary?, onSave: @escaping (Anniversary?, String, CivilDate, Bool, Int) -> Void, onDelete: @escaping (Anniversary) -> Void) {
        self.item = item; self.onSave = onSave; self.onDelete = onDelete
        _title = State(initialValue: item?.title ?? "")
        _date = State(initialValue: item.flatMap { CivilDate(iso: $0.date) } ?? .today())
        _remind = State(initialValue: item?.remind ?? true)
        _daysBefore = State(initialValue: item?.daysBefore ?? 0)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What (e.g. Wedding anniversary)", text: $title)
                    CivilDatePicker(label: "Original date", date: $date)
                }
                ReminderControls(remind: $remind, daysBefore: $daysBefore)
                if let item {
                    Section { Button("Delete", role: .destructive) { confirmDelete = true } }
                        .confirmationDialog("Delete “\(item.title)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) { onDelete(item); dismiss() }
                        } message: { Text("Its reminder is cancelled too.") }
                }
            }
            .navigationTitle(item == nil ? "Add anniversary" : "Edit anniversary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(item, title, date, remind, daysBefore); dismiss() }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: - Countdowns

struct CountdownsView: View {
    let host: ToolHost
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Query(sort: [SortDescriptor(\Countdown.target)]) private var all: [Countdown]
    @State private var editing: Countdown?
    @State private var creating = false

    var body: some View {
        let list = all.filter(\.pinned) + all.filter { !$0.pinned }
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let now = CivilDateTime.now()
            List {
                Section {
                    InfoBanner(text: "Add the “Countdown” widget from your Home Screen (touch and hold, then +), and type the event and date in its settings.")
                }
                if list.isEmpty {
                    ContentUnavailableView("No countdowns", systemImage: "hourglass", description: Text("Count down to trips, exams, festivals or launches."))
                }
                ForEach(list) { c in
                    if let target = CivilDateTime(iso: c.target) {
                        let r = DateMath.remaining(target, now: now)
                        Button { editing = c } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(verbatim: c.title).font(.headline).foregroundStyle(.primary).lineLimit(1)
                                    Spacer()
                                    if c.pinned { Image(systemName: "pin.fill").foregroundStyle(Color.accentColor).accessibilityLabel("Pinned") }
                                }
                                Text(r.passed ? "\(plural(r.days, "day")) ago" : "\(r.days) d  \(r.hours) h  \(r.minutes) m")
                                    .font(.system(size: 30, weight: .light, design: .rounded)).monospacedDigit()
                                    .foregroundStyle(r.passed ? .secondary : .primary)
                                Text(formatDate(target.date) + (target.time != .midnight ? ", " + target.time.formatted(use24h: settings.use24HourClock) : ""))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { idx in idx.map { list[$0] }.forEach { context.delete($0) }; try? context.save() }
            }
        }
        .toolbar { ToolbarItem(placement: .bottomBar) { Button { creating = true } label: { Label("New countdown", systemImage: "plus") }.labelStyle(.titleAndIcon) } }
        .sheet(item: $editing) { c in CountdownEditor(item: c, use24h: settings.use24HourClock, onSave: save, onDelete: delete) }
        .sheet(isPresented: $creating) { CountdownEditor(item: nil, use24h: settings.use24HourClock, onSave: save, onDelete: delete) }
    }

    private func save(_ existing: Countdown?, _ title: String, _ target: CivilDateTime, _ pinned: Bool) {
        let c = existing ?? { let n = Countdown(title: "", target: target.description); context.insert(n); return n }()
        c.title = title.trimmingCharacters(in: .whitespaces); c.target = target.description; c.pinned = pinned
        try? context.save()
    }

    private func delete(_ c: Countdown) { context.delete(c); try? context.save() }
}

private struct CountdownEditor: View {
    let item: Countdown?
    let use24h: Bool
    let onSave: (Countdown?, String, CivilDateTime, Bool) -> Void
    let onDelete: (Countdown) -> Void
    @State private var title: String
    @State private var date: CivilDate
    @State private var time: ClockTime
    @State private var pinned: Bool
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    init(item: Countdown?, use24h: Bool, onSave: @escaping (Countdown?, String, CivilDateTime, Bool) -> Void, onDelete: @escaping (Countdown) -> Void) {
        self.item = item; self.use24h = use24h; self.onSave = onSave; self.onDelete = onDelete
        let t0 = item.flatMap { CivilDateTime(iso: $0.target) } ?? CivilDateTime(CivilDate.today().plusDays(30), .midnight)
        _title = State(initialValue: item?.title ?? "")
        _date = State(initialValue: t0.date)
        _time = State(initialValue: t0.time)
        _pinned = State(initialValue: item?.pinned ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Event", text: $title)
                    CivilDatePicker(label: "Date", date: $date)
                    ClockPicker(label: "Time", time: $time, use24h: use24h)
                    Toggle("Pin to the top", isOn: $pinned)
                }
                if let item {
                    Section { Button("Delete", role: .destructive) { confirmDelete = true } }
                        .confirmationDialog("Delete “\(item.title)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) { onDelete(item); dismiss() }
                        } message: { Text("The countdown is removed.") }
                }
            }
            .navigationTitle(item == nil ? "New countdown" : "Edit countdown")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(item, title, CivilDateTime(date, time), pinned); dismiss() }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: - Calendar Planner

private let remindOptions: [Int?] = [nil, 0, 10, 30, 60, 1440]
private func remindLabel(_ m: Int?) -> String {
    switch m { case nil: return "No reminder"; case 0: return "At start"; case 1440: return "1 day before"; case 60: return "1 hour before"; default: return "\(m!) min before" }
}

struct CalendarPlannerView: View {
    let host: ToolHost
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Query(sort: [SortDescriptor(\CalendarEvent.date), SortDescriptor(\CalendarEvent.start)]) private var events: [CalendarEvent]
    @State private var month = CivilDate.today().startOfMonth
    @State private var selected = CivilDate.today()
    @State private var editing: CalendarEvent?
    @State private var creating = false

    var body: some View {
        let dayEvents = events.filter { $0.date == selected.description }
        let dotted = Set(events.compactMap { CivilDate(iso: $0.date) })
        List {
            Section {
                MonthHeader(month: $month)
                MonthGrid(month: month, dotted: dotted, selected: selected, allowFuture: true) { selected = $0 }
                if month != CivilDate.today().startOfMonth {
                    Button("Today") { month = CivilDate.today().startOfMonth; selected = .today() }.frame(maxWidth: .infinity)
                }
            }
            Section {
                if dayEvents.isEmpty { Text("No events. Tap “New event” to add one.").foregroundStyle(.secondary) }
                ForEach(dayEvents) { e in
                    Button { editing = e } label: {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading) {
                                Text(e.start.flatMap(ClockTime.init(iso:))?.formatted(use24h: settings.use24HourClock) ?? "All day").font(.subheadline.weight(.semibold))
                                if let end = e.end.flatMap(ClockTime.init(iso:)) { Text(end.formatted(use24h: settings.use24HourClock)).font(.footnote).foregroundStyle(.secondary) }
                            }
                            .frame(width: 76, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: e.title).font(.headline).foregroundStyle(.primary)
                                if !e.notes.isEmpty { Text(verbatim: e.notes).font(.footnote).foregroundStyle(.secondary).lineLimit(2) }
                                if e.remindBefore != nil { Text("🔔 " + remindLabel(e.remindBefore)).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                .onDelete { idx in idx.map { dayEvents[$0] }.forEach(delete) }
            } header: { Text(selected.date().formatted(.dateTime.weekday(.wide).day().month(.wide))) }
              footer: { Text("Events are stored only in Time Tools, not in your iPhone's Calendar.") }
        }
        .toolbar { ToolbarItem(placement: .bottomBar) { Button { creating = true } label: { Label("New event", systemImage: "plus") }.labelStyle(.titleAndIcon) } }
        .sheet(item: $editing) { e in EventEditor(event: e, defaultDate: selected, use24h: settings.use24HourClock, onSave: save, onDelete: delete) }
        .sheet(isPresented: $creating) { EventEditor(event: nil, defaultDate: selected, use24h: settings.use24HourClock, onSave: save, onDelete: delete) }
    }

    private func save(_ draft: EventDraft) {
        let e = draft.existing ?? { let n = CalendarEvent(date: draft.date.description, title: ""); context.insert(n); return n }()
        e.title = draft.title.trimmingCharacters(in: .whitespaces); e.notes = draft.notes.trimmingCharacters(in: .whitespaces)
        e.date = draft.date.description
        e.start = draft.allDay ? nil : draft.start.iso
        e.end = draft.allDay ? nil : draft.end.iso
        e.remindBefore = draft.allDay && draft.remind != nil ? 0 : draft.remind
        try? context.save()
        selected = draft.date
        month = draft.date.startOfMonth
        Notifier.shared.sync(reminder: Reminders.event(id: e.uid, title: e.title, notes: e.notes, date: draft.date, start: e.start.flatMap(ClockTime.init(iso:)),
                                                       remindBefore: e.remindBefore, now: .now()), key: "event-\(e.uid)")
        if e.remindBefore != nil { Task { await Notifier.shared.requestPermission() } }
    }

    private func delete(_ e: CalendarEvent) {
        Notifier.shared.cancel(["event-\(e.uid)"])
        context.delete(e)
        try? context.save()
    }
}

struct EventDraft {
    var existing: CalendarEvent?
    var title: String, notes: String, date: CivilDate, allDay: Bool, start: ClockTime, end: ClockTime, remind: Int?
}

private struct EventEditor: View {
    let event: CalendarEvent?
    let use24h: Bool
    let onSave: (EventDraft) -> Void
    let onDelete: (CalendarEvent) -> Void
    @State private var draft: EventDraft
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    init(event: CalendarEvent?, defaultDate: CivilDate, use24h: Bool, onSave: @escaping (EventDraft) -> Void, onDelete: @escaping (CalendarEvent) -> Void) {
        self.event = event; self.use24h = use24h; self.onSave = onSave; self.onDelete = onDelete
        _draft = State(initialValue: EventDraft(existing: event, title: event?.title ?? "", notes: event?.notes ?? "",
                                                date: event.flatMap { CivilDate(iso: $0.date) } ?? defaultDate, allDay: event != nil && event?.start == nil,
                                                start: event?.start.flatMap(ClockTime.init(iso:)) ?? ClockTime(10, 0),
                                                end: event?.end.flatMap(ClockTime.init(iso:)) ?? ClockTime(11, 0), remind: event?.remindBefore))
    }

    var body: some View {
        let endErr = !draft.allDay && !(draft.end > draft.start) ? "End must be after the start" : nil
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $draft.title)
                    CivilDatePicker(label: "Date", date: $draft.date)
                    Toggle("All day", isOn: $draft.allDay)
                    if !draft.allDay {
                        ClockPicker(label: "Start", time: $draft.start, use24h: use24h)
                        ClockPicker(label: "End", time: $draft.end, use24h: use24h)
                        if let endErr { Label(endErr, systemImage: "exclamationmark.circle.fill").font(.footnote).foregroundStyle(Kolam.danger) }
                    }
                    Picker("Reminder", selection: $draft.remind) {
                        ForEach(draft.allDay ? [nil, 0] : remindOptions, id: \.self) { Text(draft.allDay && $0 == 0 ? "At 9:00 am that day" : remindLabel($0)).tag($0) }
                    }
                }
                Section("Notes") { TextField("Notes (optional)", text: $draft.notes, axis: .vertical).lineLimit(2...6) }
                if let event {
                    Section { Button("Delete event", role: .destructive) { confirmDelete = true } }
                        .confirmationDialog("Delete event?", isPresented: $confirmDelete, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) { onDelete(event); dismiss() }
                        } message: { Text("“\(event.title)” and its reminder are removed.") }
                }
            }
            .navigationTitle(event == nil ? "New event" : "Edit event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(draft); dismiss() }.disabled(draft.title.trimmingCharacters(in: .whitespaces).isEmpty || endErr != nil)
                }
            }
        }
    }
}

// MARK: - Age Milestones

struct MilestonesView: View {
    let host: ToolHost
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Query(sort: \CustomMilestone.createdAt) private var custom: [CustomMilestone]
    @State private var birthDate: CivilDate?
    @State private var birthTime: ClockTime
    @State private var adding = false

    init(host: ToolHost) {
        self.host = host
        _birthDate = State(initialValue: host.restored.flatMap { CivilDate(iso: $0.str("date")) })
        _birthTime = State(initialValue: host.restored.flatMap { ClockTime(iso: $0.str("time")) } ?? .midnight)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let now = CivilDateTime.now()
            Form {
                Section {
                    if let b = birthDate {
                        CivilDatePicker(label: "Date of birth", date: Binding(get: { b }, set: { birthDate = $0 }))
                    } else {
                        Button("Choose date of birth") { birthDate = CivilDate.today().plusMonths(-12 * 25) }
                    }
                    ClockPicker(label: "Time (optional)", time: $birthTime, use24h: settings.use24HourClock)
                } footer: { Text(host.tool.description) }
                if let b = birthDate {
                    let birth = CivilDateTime(b, birthTime)
                    if birth > now {
                        Section { InfoBanner(text: "The date of birth is in the future.", tone: .error) }
                    } else {
                        content(birth: birth, b: b, now: now)
                    }
                } else {
                    Section { InfoBanner(text: "Choose a date of birth to see your milestones.") }
                }
            }
        }
        .sheet(isPresented: $adding) { CustomMilestoneSheet { label, amount, unit in
            context.insert(CustomMilestone(label: label, amount: amount, unit: unit.rawValue)); try? context.save()
        } }
    }

    @ViewBuilder private func content(birth: CivilDateTime, b: CivilDate, now: CivilDateTime) -> some View {
        let lived = MilestoneMath.lived(birth, now)
        Section("You've lived") {
            ForEach([MilestoneUnit.days, .weeks, .months, .hours, .minutes, .seconds], id: \.self) { u in
                LabeledContent(u.rawValue) { Text(grouped(lived[u] ?? 0)).monospacedDigit() }
            }
        }
        let builtins = MilestoneMath.builtin.map { Milestone(label: MilestoneMath.label($0.0, $0.1), amount: $0.0, unit: $0.1, at: MilestoneMath.reachedAt(birth, $0.0, $0.1)) }
        let customs = custom.compactMap { m in MilestoneUnit(rawValue: m.unit).map { Milestone(label: m.label, amount: m.amount, unit: $0, at: MilestoneMath.reachedAt(birth, m.amount, $0), custom: true, customId: m.uid) } }
        let all = builtins + customs
        let upcoming = all.filter { $0.at > now }.sorted { $0.at < $1.at }
        let past = all.filter { !($0.at > now) }.sorted { $0.at > $1.at }
        Section {
            ForEach(upcoming.prefix(8)) { row($0, now) }
        } header: {
            HStack { Text("Coming up"); Spacer(); Button("Add your own") { adding = true } }
        }
        if !past.isEmpty { Section("Already reached") { ForEach(past.prefix(8)) { row($0, now) } } }
        SaveToHistoryButton {
            host.saveToHistory("Born \(formatDate(b)) · \(grouped(lived[.days] ?? 0)) days lived", detail: "Age milestones",
                               payload: ["date": b.description, "time": birthTime.iso])
        }
    }

    private func row(_ m: Milestone, _ now: CivilDateTime) -> some View {
        let days = CivilDate.daysBetween(now.date, m.at.date)
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(m.label)
                Text(formatLongDay(m.at.date) + (days > 0 ? " · in \(grouped(days)) days" : (days == 0 ? " · today!" : "")))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if m.custom, let id = m.customId {
                Button { if let c = custom.first(where: { $0.uid == id }) { context.delete(c); try? context.save() } } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless).accessibilityLabel("Delete \(m.label)")
            }
        }
    }
}

private struct CustomMilestoneSheet: View {
    let onAdd: (String, Int, MilestoneUnit) -> Void
    @State private var label = ""
    @State private var amount = ""
    @State private var unit = MilestoneUnit.days
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let a = Int(amount)
        NavigationStack {
            Form {
                NumberField(label: "Amount", text: $amount, allowDecimal: false)
                Picker("Unit", selection: $unit) { ForEach(MilestoneUnit.allCases) { Text($0.label).tag($0) } }
                TextField("Name (optional)", text: $label)
            }
            .navigationTitle("Custom milestone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let name = label.trimmingCharacters(in: .whitespaces)
                        onAdd(name.isEmpty ? MilestoneMath.label(a!, unit) : name, a!, unit)
                        dismiss()
                    }
                    .disabled(a == nil || a! <= 0)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Daily Streak Counter

struct StreaksView: View {
    let host: ToolHost
    @Environment(\.modelContext) private var context
    @Query(sort: \StreakActivity.createdOn) private var activities: [StreakActivity]
    @State private var adding = false
    @State private var newName = ""

    var body: some View {
        let today = CivilDate.today()
        List {
            if activities.isEmpty {
                ContentUnavailableView("No activities yet", systemImage: "flame", description: Text("Track a daily activity — practice, workout, no sugar — and keep the streak alive."))
            }
            ForEach(activities) { a in
                let done = a.doneSet
                let s = StreakMath.stats(done, today: today, since: CivilDate(iso: a.createdOn) ?? today)
                HStack {
                    NavigationLink { StreakDetail(activity: a) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: a.name).font(.headline)
                                Text("🔥 \(s.current) · best \(s.longest)").font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(s.current)").font(.title.weight(.semibold)).monospacedDigit().foregroundStyle(Color.accentColor)
                        }
                    }
                    Button { toggle(a, today) } label: {
                        Image(systemName: done.contains(today) ? "checkmark.circle.fill" : "circle").font(.title2)
                            .foregroundStyle(done.contains(today) ? Kolam.success : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Done today: \(a.name)")
                    .accessibilityAddTraits(done.contains(today) ? .isSelected : [])
                }
            }
            .onDelete { idx in idx.map { activities[$0] }.forEach(context.delete); try? context.save() }
        }
        .toolbar { ToolbarItem(placement: .bottomBar) { Button { adding = true } label: { Label("New activity", systemImage: "plus") }.labelStyle(.titleAndIcon) } }
        .alert("New activity", isPresented: $adding) {
            TextField("Activity", text: $newName)
            Button("Add") {
                let n = newName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { context.insert(StreakActivity(name: String(n.prefix(60)), createdOn: CivilDate.today().description)); try? context.save() }
                newName = ""
            }
            Button("Cancel", role: .cancel) { newName = "" }
        }
        .sensoryFeedback(.success, trigger: activities.map(\.doneDays.count))
    }

    private func toggle(_ a: StreakActivity, _ d: CivilDate) { StreakDetail.toggle(a, d, context) }
}

struct StreakDetail: View {
    @Bindable var activity: StreakActivity
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var month = CivilDate.today().startOfMonth
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmDelete = false

    static func toggle(_ a: StreakActivity, _ d: CivilDate, _ context: ModelContext) {
        guard !(d > CivilDate.today()) else { return }
        if let i = a.doneDays.firstIndex(of: d.description) { a.doneDays.remove(at: i) } else { a.doneDays.append(d.description) }
        try? context.save()
    }

    var body: some View {
        let today = CivilDate.today()
        let done = activity.doneSet
        let s = StreakMath.stats(done, today: today, since: CivilDate(iso: activity.createdOn) ?? today)
        List {
            Section {
                HStack {
                    ForEach([("Current", s.current), ("Longest", s.longest), ("Total days", s.totalDays)], id: \.0) { label, v in
                        VStack {
                            Text("\(v)").font(.title.weight(.semibold)).monospacedDigit()
                            Text(label).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            Section {
                MonthHeader(month: $month, canGoForward: month < today.startOfMonth)
                MonthGrid(month: month, marked: done) { StreakDetail.toggle(activity, $0, context) }
            } footer: { Text("Tap a day to mark it done or not done.") }
        }
        .navigationTitle(Text(verbatim: activity.name))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Rename") { newName = activity.name; renaming = true }
                    Button("Delete", role: .destructive) { confirmDelete = true }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("More")
            }
        }
        .alert("Rename", isPresented: $renaming) {
            TextField("Activity", text: $newName)
            Button("Save") { let n = newName.trimmingCharacters(in: .whitespaces); if !n.isEmpty { activity.name = n; try? context.save() } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete “\(activity.name)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { context.delete(activity); try? context.save(); dismiss() }
        } message: { Text("Its whole history is deleted.") }
    }
}
