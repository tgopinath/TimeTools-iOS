import SwiftUI
import SwiftData
import TimeToolsCore

// MARK: - Work Hours

private struct SessionRow: Identifiable, Equatable {
    let id = UUID()
    var start: ClockTime
    var end: ClockTime
}

struct WorkHoursView: View {
    let host: ToolHost
    @Environment(AppSettings.self) private var settings
    @State private var sessions: [SessionRow]
    @State private var brk: String
    @State private var std: String
    @State private var submitted: Bool

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        var rows: [SessionRow] = []
        if let arr = p?.values["sessions"] as? [[String: Any]] {
            rows = arr.compactMap { o in
                guard let s = (o["s"] as? String).flatMap(ClockTime.init(iso:)), let e = (o["e"] as? String).flatMap(ClockTime.init(iso:)) else { return nil }
                return SessionRow(start: s, end: e)
            }
        }
        _sessions = State(initialValue: rows.isEmpty ? [SessionRow(start: ClockTime(9, 0), end: ClockTime(18, 0))] : rows)
        _brk = State(initialValue: p?.str("break", "60") ?? "60")
        _std = State(initialValue: p?.str("std", "8") ?? "8")
        _submitted = State(initialValue: p != nil)
    }

    var body: some View {
        let breakMin = Int(brk), stdHours = Double(std)
        let breakErr = breakMin == nil ? "Enter break" : ((breakMin! < 0 || breakMin! > 1440) ? "Break must be 0–1440" : nil)
        let stdErr = stdHours == nil ? "Enter standard hours" : ((stdHours! < 0 || stdHours! > 24) ? "Standard hours must be 0–24" : nil)
        let outcome: Result<WorkHoursResult, TimeToolsError>? = (submitted && breakErr == nil && stdErr == nil) ? Result {
            try WorkHoursMath.calculate(sessions.map { WorkSession($0.start, $0.end) }, breakMinutes: breakMin!, standardMinutes: Int(stdHours! * 60))
        }.mapError { $0 as? TimeToolsError ?? TimeToolsError("Check the times") } : nil

        Form {
            Section {
                ForEach($sessions) { $s in
                    let i = (sessions.firstIndex(of: s) ?? 0) + 1
                    ClockPicker(label: "Start \(i)", time: $s.start, use24h: settings.use24HourClock)
                    ClockPicker(label: "End \(i)", time: $s.end, use24h: settings.use24HourClock)
                }
                .onDelete { if sessions.count > $0.count { sessions.remove(atOffsets: $0) } }
                Button { sessions.append(SessionRow(start: ClockTime(14, 0), end: ClockTime(18, 0))) } label: { Label("Add another session", systemImage: "plus") }
            } header: { Text("Sessions") } footer: { Text("An end time earlier than the start counts as past midnight (night shift). " + host.tool.description) }
            Section {
                NumberField(label: "Unpaid breaks", text: $brk, suffix: "min", error: submitted ? breakErr : nil, allowDecimal: false)
                NumberField(label: "Standard day", text: $std, suffix: "h", error: submitted ? stdErr : nil)
            }
            FormActions(onPrimary: { submitted = true }, onReset: {
                sessions = [SessionRow(start: ClockTime(9, 0), end: ClockTime(18, 0))]; brk = "60"; std = "8"; submitted = false
            })
            switch outcome {
            case .failure(let e)?: Section { InfoBanner(text: e.message, tone: .error) }
            case .success(let r)?:
                let lines: [ResultLine] = {
                    var l = [ResultLine(label: "Hours worked", value: WorkHoursMath.hm(r.workedMinutes), emphasized: true),
                             ResultLine(label: "Decimal hours", value: String(format: "%.2f", Double(r.workedMinutes) / 60)),
                             ResultLine(label: "Time at work", value: WorkHoursMath.hm(r.grossMinutes)),
                             ResultLine(label: "Breaks", value: WorkHoursMath.hm(r.breakMinutes))]
                    if r.overtimeMinutes > 0 { l.append(ResultLine(label: "Overtime", value: WorkHoursMath.hm(r.overtimeMinutes))) }
                    if r.shortfallMinutes > 0 { l.append(ResultLine(label: "Short of a standard day by", value: WorkHoursMath.hm(r.shortfallMinutes))) }
                    return l
                }()
                ResultSection(host: host, lines: lines, shareTitle: "Work hours")
                SaveToHistoryButton {
                    host.saveToHistory("Worked \(WorkHoursMath.hm(r.workedMinutes))" + (r.overtimeMinutes > 0 ? " (+\(WorkHoursMath.hm(r.overtimeMinutes)) OT)" : ""), detail: "Work hours",
                                       payload: ["sessions": sessions.map { ["s": $0.start.iso, "e": $0.end.iso] }, "break": brk, "std": std])
                }
            case nil: EmptyView()
            }
        }
    }
}

// MARK: - Sleep

struct SleepView: View {
    let host: ToolHost
    @Environment(AppSettings.self) private var settings
    @State private var wakeMode = true
    @State private var time = ClockTime(6, 30)
    @State private var bed = ClockTime(23, 0)
    @State private var wake = ClockTime(7, 0)

    var body: some View {
        let use24 = settings.use24HourClock
        let options = wakeMode ? SleepMath.bedtimes(for: time) : SleepMath.wakeTimes(for: time)
        let lines = options.enumerated().map { i, o in
            ResultLine(label: "\(o.1) cycles · \(String(format: "%g", Double(o.1) * 1.5)) h of sleep" + (i < 2 ? " (recommended)" : ""), value: o.0.formatted(use24h: use24), emphasized: i == 0)
        }
        let mins = SleepMath.duration(bed: bed, wake: wake)
        Form {
            Section {
                Picker("Mode", selection: $wakeMode) { Text("I want to wake at…").tag(true); Text("I'm going to bed at…").tag(false) }
                    .pickerStyle(.segmented)
                HStack {
                    ClockPicker(label: wakeMode ? "Wake-up time" : "Bedtime", time: $time, use24h: use24)
                    if !wakeMode { Button("Now") { time = .now() }.buttonStyle(.bordered) }
                }
            } footer: { Text(host.tool.description) }
            ResultSection(host: host, lines: lines, title: wakeMode ? "Try to fall asleep by" : "Set your alarm for", shareTitle: "Sleep times",
                          note: "Based on ~90-minute sleep cycles plus about 15 minutes to fall asleep. An estimate, not medical advice — sleep needs differ.")
            Section("Sleep duration") {
                ClockPicker(label: "Bed", time: $bed, use24h: use24)
                ClockPicker(label: "Wake", time: $wake, use24h: use24)
                InfoBanner(text: "\(mins / 60) h \(mins % 60) min in bed" + (mins < 420 ? " — less than the 7 hours most adults need." : "."), tone: mins < 420 ? .warning : .info)
            }
        }
    }
}

// MARK: - Travel

struct TravelView: View {
    let host: ToolHost
    @Environment(AppSettings.self) private var settings
    @State private var distance: String
    @State private var mode: TransportMode
    @State private var speed: String
    @State private var stops: String
    @State private var cost: String
    @State private var useDeparture = false
    @State private var depDate = CivilDate.today()
    @State private var depTime = ClockTime.now()
    @State private var submitted: Bool

    init(host: ToolHost) {
        self.host = host
        let p = host.restored
        let m = TransportMode(rawValue: p?.str("m") ?? "") ?? .highway
        _distance = State(initialValue: p?.str("d") ?? "")
        _mode = State(initialValue: m)
        _speed = State(initialValue: p?.str("s", String(m.typicalKmh)) ?? String(TransportMode.highway.typicalKmh))
        _stops = State(initialValue: p?.str("stops", "0") ?? "0")
        _cost = State(initialValue: p?.str("c") ?? "")
        _submitted = State(initialValue: p != nil)
    }

    private func dec(_ s: String) -> Decimal? {
        let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
        guard !t.isEmpty, Double(t) != nil else { return nil }
        return Decimal(string: t, locale: Locale(identifier: "en_US_POSIX"))
    }

    var body: some View {
        let d = dec(distance), s = dec(speed), st = Int(stops), c = dec(cost)
        let dErr = d == nil ? "Enter distance" : ((d! <= 0 || d! > 40_000) ? "Distance must be more than 0 and at most 40000" : nil)
        let sErr = s == nil ? "Enter average speed" : ((s! <= 0 || s! > 1200) ? "Average speed must be more than 0 and at most 1200" : nil)
        let stErr = st == nil ? "Enter stop time" : ((st! < 0 || st! > 10_000) ? "Stop time must be 0–10000" : nil)
        let cErr = !cost.isEmpty && (c == nil || c! < 0) ? "Cost per km must be a number of at least 0" : nil
        let r = (submitted && dErr == nil && sErr == nil && stErr == nil && cErr == nil)
            ? try? TravelMath.calculate(distanceKm: d!, speedKmh: s!, departure: useDeparture ? CivilDateTime(depDate, depTime) : nil, costPerKm: c, stopMinutes: st!) : nil

        Form {
            Section {
                NumberField(label: "Distance", text: $distance, suffix: "km", error: submitted ? dErr : nil)
                Picker("Travelling by", selection: Binding(get: { mode }, set: { mode = $0; if $0 != .custom { speed = String($0.typicalKmh) } })) {
                    ForEach(TransportMode.allCases) { Text($0.label).tag($0) }
                }
                NumberField(label: "Average speed", text: Binding(get: { speed }, set: { speed = $0; if String(mode.typicalKmh) != $0 { mode = .custom } }), suffix: "km/h",
                            error: submitted ? sErr : nil, supporting: mode != .custom ? "Typical for \(mode.label.lowercased()) — change it for your route" : nil)
                NumberField(label: "Stops and breaks", text: $stops, suffix: "min", error: submitted ? stErr : nil, allowDecimal: false)
                NumberField(label: "Cost per km (optional)", text: $cost, prefix: "₹", error: submitted ? cErr : nil, supporting: "Fuel or fare per km, if you want a trip cost")
                Toggle("Show arrival time", isOn: $useDeparture)
                if useDeparture {
                    CivilDatePicker(label: "Leaving", date: $depDate)
                    ClockPicker(label: "At", time: $depTime, use24h: settings.use24HourClock)
                }
            } footer: { Text(host.tool.description) }
            FormActions(onPrimary: { submitted = true }, onReset: { distance = ""; cost = ""; stops = "0"; submitted = false })
            if let r {
                let lines: [ResultLine] = {
                    var l = [ResultLine(label: "Travel time", value: WorkHoursMath.hm(r.minutes).replacingOccurrences(of: " 00 min", with: ""), emphasized: true)]
                    if let a = r.arrival {
                        l.append(ResultLine(label: "Arrive", value: (a.date != depDate ? a.date.date().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) + ", " : "")
                                            + a.time.formatted(use24h: settings.use24HourClock)))
                    }
                    if let cost = r.cost { l.append(ResultLine(label: "Estimated cost", value: "₹" + NSDecimalNumber(decimal: cost).stringValue)) }
                    return l
                }()
                ResultSection(host: host, lines: lines, shareTitle: "Travel time", note: "Uses a steady average speed. Real journeys vary with traffic, weather and route.")
                SaveToHistoryButton {
                    host.saveToHistory("\(distance) km at \(speed) km/h → \(WorkHoursMath.hm(r.minutes))", detail: mode.label,
                                       payload: ["d": distance, "m": mode.rawValue, "s": speed, "stops": stops, "c": cost])
                }
            }
        }
    }
}

// MARK: - Meeting Planner

struct MeetingView: View {
    let host: ToolHost
    @Environment(AppSettings.self) private var settings
    @Query(sort: \WorldClockCity.position) private var saved: [WorldClockCity]
    @State private var date = CivilDate.today().plusDays(1)
    @State private var start = ClockTime(10, 0)
    @State private var end = ClockTime(11, 0)
    @State private var hostZone = TimeZone.current.identifier
    @State private var zones: [String] = []
    @State private var picking = false

    var body: some View {
        let use24 = settings.use24HourClock
        let all = ([hostZone] + zones).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.compactMap(TimeZone.init(identifier:))
        let hz = TimeZone(identifier: hostZone) ?? .current
        let result = MeetingMath.convert(date: date, start: start, end: end, hostZone: hz, zones: all)
        let lines = result.map { pt in
            ResultLine(label: WorldClockMath.cityName(pt.zoneId) + (pt.zoneId == hostZone ? " (host)" : ""),
                       value: (pt.start.date != date ? pt.start.date.date().formatted(.dateTime.weekday(.abbreviated).day()) + ", " : "")
                           + pt.start.time.formatted(use24h: use24) + "–" + pt.end.time.formatted(use24h: use24) + (pt.withinWorkHours ? "" : " ⚠"))
        }
        let quick = saved.map(\.zoneId).filter { !zones.contains($0) && $0 != hostZone }
        Form {
            Section {
                CivilDatePicker(label: "Date", date: $date)
                ClockPicker(label: "Start", time: $start, use24h: use24)
                ClockPicker(label: "End", time: $end, use24h: use24)
            } footer: {
                Text("Times above are in \(WorldClockMath.cityName(hostZone)) (\(WorldClockMath.offsetLabel(hz, at: CivilDateTime(date, start).date(WorldClockMath.calendar(hz))))). " + host.tool.description)
            }
            Section {
                if !quick.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack { ForEach(quick, id: \.self) { z in Button(WorldClockMath.cityName(z)) { zones.append(z) }.buttonStyle(.bordered) } }
                    }
                }
                Button { picking = true } label: { Label("Add participant time zone", systemImage: "plus") }
                ForEach(zones, id: \.self) { z in
                    HStack {
                        Text(WorldClockMath.cityName(z))
                        Spacer()
                        Button("Make host") {
                            let old = hostZone
                            hostZone = z
                            zones.removeAll { $0 == z }
                            if !zones.contains(old) { zones.append(old) }
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .onDelete { zones.remove(atOffsets: $0) }
            } header: { Text("Participants") } footer: { Text(quick.isEmpty ? "Swipe to remove." : "Quick add from your world clock. Swipe to remove.") }
            ResultSection(host: host, lines: lines, title: "Everyone's local time", shareTitle: "Meeting on \(formatDate(date))", note: "⚠ = outside 9 am–6 pm on a weekday for that person.")
        }
        .sheet(isPresented: $picking) {
            CityPicker(title: "Add a time zone", existing: Set(zones + [hostZone])) { cz in if cz.zoneId != hostZone && !zones.contains(cz.zoneId) { zones.append(cz.zoneId) } }
        }
    }
}
