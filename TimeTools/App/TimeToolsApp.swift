import SwiftUI
import SwiftData
import TimeToolsCore

/// Time Tools for iPhone: a native SwiftUI rewrite of the Android app (tgopinath/android-utility-portfolio,
/// apps/time-tools). Everything stays on the iPhone; alarms, timers and reminders use local notifications.
@main
struct TimeToolsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var settings = AppSettings()
    private let container: ModelContainer = {
        do { return try ModelContainer(for: Schema(AppSchema.models)) } catch { fatalError("Couldn't open the database: \(error)") }
    }()

    var body: some Scene {
        WindowGroup {
            RootView()
                .localized()
                .environment(settings)
                .preferredColorScheme(settings.theme == .system ? nil : (settings.theme == .dark ? .dark : .light))
                .modifier(BackgroundWork(settings: settings, context: container.mainContext))
        }
        .modelContainer(container)
    }
}

/// Catches up on what finished while the app was closed (Android did this in its alarm receiver):
/// records ended Pomodoro phases, marks finished timers and keeps alarm snoozes working.
private struct BackgroundWork: ViewModifier {
    let settings: AppSettings
    let context: ModelContext
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .onAppear {
                Notifier.shared.onDelivered = { _ in catchUp() }
                catchUp()
            }
            .onChange(of: phase) { _, p in if p == .active { catchUp() } }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    catchUp()
                }
            }
    }

    @MainActor private func catchUp() {
        PomodoroEngine.catchUp(settings: settings, context: context)
        TimerEngine.markFinished(context: context)
    }
}

/// A tool to open, with the inputs of a history entry when it was reopened from History.
struct ToolRoute: Hashable {
    let toolId: String
    var payload: String? = nil
}

struct RootView: View {
    var body: some View {
        TabView {
            NavigationStack { HomeView() }
                .tabItem { Label("Tools", systemImage: "square.grid.2x2") }
            NavigationStack { HistoryView() }
                .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
}

// MARK: - Home

struct HomeView: View {
    @Environment(AppSettings.self) private var settings
    @State private var query = ""
    @State private var category: ToolCategory?

    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        List {
            if searching {
                let hits = Catalog.all.filter { $0.matches(query) }
                if hits.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    Section("Results") { ForEach(hits) { ToolRow(tool: $0) } }
                }
            } else {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            CategoryChip(title: "All", selected: category == nil) { category = nil }
                            ForEach(Catalog.categories) { c in
                                CategoryChip(title: c.title, selected: category == c) { category = category == c ? nil : c }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
                }
                if category == nil {
                    let favorites = settings.favoriteIds.compactMap(Catalog.tool)
                    if !favorites.isEmpty { Section("Favourites") { ForEach(favorites) { ToolRow(tool: $0) } } }
                    let recents = settings.recentIds.compactMap(Catalog.tool).filter { !settings.isFavorite($0.id) }
                    if !recents.isEmpty {
                        Section {
                            ForEach(recents.prefix(4)) { ToolRow(tool: $0) }
                        } header: {
                            HStack { Text("Recent"); Spacer(); Button("Clear") { settings.clearRecents() }.font(.footnote) }
                        }
                    }
                    Section("Popular") { ForEach(Catalog.all.filter(\.featured)) { ToolRow(tool: $0) } }
                }
                ForEach(category.map { [$0] } ?? Catalog.categories) { c in
                    Section(c.title) { ForEach(Catalog.all.filter { $0.category == c }) { ToolRow(tool: $0) } }
                }
            }
        }
        .navigationTitle("Time Tools")
        .searchable(text: $query, prompt: "Search 15 tools")
        .navigationDestination(for: ToolRoute.self) { ToolScreen(route: $0) }
    }
}

private struct CategoryChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.medium))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? Color.accentColor : Color(.secondarySystemBackground), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ToolRow: View {
    let tool: ToolDefinition
    var body: some View {
        NavigationLink(value: ToolRoute(toolId: tool.id)) {
            HStack(spacing: 14) {
                Image(systemName: tool.icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tool.title).font(.body)
                    Text(tool.description).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .padding(.vertical, 2)
        }
    }
}

// MARK: - Tool screen

struct ToolScreen: View {
    let route: ToolRoute
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @State private var host: ToolHost?

    var body: some View {
        Group {
            if let tool = Catalog.tool(route.toolId) {
                if let host {
                    Catalog.content(for: tool, host: host)
                        .scrollDismissesKeyboard(.interactively)
                        .navigationTitle(tool.title)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button { settings.toggleFavorite(tool.id) } label: {
                                    Image(systemName: settings.isFavorite(tool.id) ? "star.fill" : "star")
                                }
                                .accessibilityLabel(settings.isFavorite(tool.id) ? "Remove from favourites" : "Add to favourites")
                            }
                            ToolbarItemGroup(placement: .keyboard) {
                                Spacer()
                                Button("Done") { hideKeyboard() }
                            }
                        }
                        .overlay(alignment: .bottom) {
                            if let message = host.toast {
                                Text(message).font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 16).padding(.vertical, 10)
                                    .background(.regularMaterial, in: Capsule())
                                    .padding(.bottom, 16)
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                        }
                        .animation(.easeOut(duration: 0.2), value: host.toast)
                } else {
                    ProgressView()
                }
            } else {
                ContentUnavailableView("Tool not found", systemImage: "questionmark.circle")
            }
        }
        .onAppear {
            guard host == nil, let tool = Catalog.tool(route.toolId) else { return }
            host = ToolHost(tool: tool, restoredJSON: route.payload, context: context)
            settings.opened(tool.id)
        }
    }
}

// MARK: - History

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \HistoryEntry.createdAt, order: .reverse) private var entries: [HistoryEntry]
    @State private var query = ""
    @State private var confirmClear = false

    private var filtered: [HistoryEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return entries }
        return entries.filter { $0.summary.lowercased().contains(q) || $0.detail.lowercased().contains(q) || (Catalog.tool($0.toolId)?.title.lowercased().contains(q) ?? false) }
    }

    var body: some View {
        Group {
            if entries.isEmpty {
                ContentUnavailableView("No history yet", systemImage: "clock.arrow.circlepath",
                                       description: Text("Results you save from the planners and milestones appear here. Tap one to open it again."))
            } else {
                List {
                    ForEach(filtered) { entry in
                        NavigationLink(value: ToolRoute(toolId: entry.toolId, payload: entry.payload)) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.summary).font(.body).lineLimit(2)
                                Text("\(Catalog.tool(entry.toolId)?.title ?? entry.toolId) · \(entry.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { offsets in
                        let items = offsets.map { filtered[$0] }
                        items.forEach(context.delete)
                        try? context.save()
                    }
                }
                .searchable(text: $query, prompt: "Search history")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Clear", role: .destructive) { confirmClear = true }
                    }
                }
                .confirmationDialog("Clear all history?", isPresented: $confirmClear, titleVisibility: .visible) {
                    Button("Clear History", role: .destructive) {
                        try? context.delete(model: HistoryEntry.self)
                        try? context.save()
                    }
                } message: { Text("This removes every saved result from this iPhone.") }
            }
        }
        .navigationTitle("History")
        .navigationDestination(for: ToolRoute.self) { ToolScreen(route: $0) }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var context
    @State private var confirmDelete = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                NotificationStatusRow()
            } header: { Text("Notifications") } footer: { Text("Needed for alarms, timers, Pomodoro and reminders.") }
            Section("Display") {
                LanguagePicker()
                Picker("Appearance", selection: $settings.theme) {
                    ForEach(ThemeMode.allCases) { Text($0.label).tag($0) }
                }
                Toggle("24-hour clock", isOn: $settings.use24HourClock)
            }
            Section {
                Button("Delete all data", role: .destructive) { confirmDelete = true }
            } footer: {
                Text("Removes history, favourites, world clocks, timers, alarms, reminders, events, streaks and Pomodoro history from this iPhone, and cancels their notifications.")
            }
            Section("About") {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                Text("Everything stays on your iPhone. No ads, no account and no tracking. Alarms, timers and reminders ring as notifications, so allow notifications for Time Tools.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Delete all data?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete All Data", role: .destructive) {
                try? context.delete(model: HistoryEntry.self)
                try? context.delete(model: WorldClockCity.self)
                try? context.delete(model: TimerItem.self)
                try? context.delete(model: AlarmItem.self)
                try? context.delete(model: PomodoroSession.self)
                try? context.delete(model: Birthday.self)
                try? context.delete(model: Anniversary.self)
                try? context.delete(model: Countdown.self)
                try? context.delete(model: CalendarEvent.self)
                try? context.delete(model: CustomMilestone.self)
                try? context.delete(model: StreakActivity.self)
                try? context.save()
                settings.resetAll()
                Notifier.shared.cancelAll()
            }
        } message: { Text("This can't be undone.") }
    }
}

struct NotificationStatusRow: View {
    @State private var allowed: Bool?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        HStack {
            Label(allowed == true ? "Allowed" : (allowed == false ? "Off" : "Checking…"), systemImage: allowed == true ? "bell.badge" : "bell.slash")
            Spacer()
            if allowed == false {
                Button("Allow") {
                    Task {
                        if await Notifier.shared.requestPermission() { allowed = true }
                        else if let url = URL(string: UIApplication.openNotificationSettingsURLString) { await UIApplication.shared.open(url) }
                    }
                }
            }
        }
        .task(id: phase) { allowed = await Notifier.shared.isAuthorized() }
    }
}
