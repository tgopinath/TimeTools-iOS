import Foundation
import UIKit
import UserNotifications
import TimeToolsCore

/// Local notifications stand in for Android's AlarmManager and WorkManager: timers, alarms (with Snooze / Stop),
/// Pomodoro phase ends, and 9 am reminders for birthdays, anniversaries and calendar events.
/// Identifiers: timer-<uid>, alarm-<uid>[-<weekday>], snooze-<uid>, pomodoro, bday-<uid>, anniv-<uid>, event-<uid>.
@MainActor final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private let center = UNUserNotificationCenter.current()
    static let alarmCategory = "ALARM"

    /// Set by the app so the delegate can snooze alarms and record Pomodoro sessions.
    var onSnooze: ((String, Int) -> Void)?
    var onDelivered: ((String) -> Void)?

    func configure() {
        center.delegate = self
        let snooze = UNNotificationAction(identifier: "SNOOZE", title: tr("Snooze"))
        let stop = UNNotificationAction(identifier: "STOP", title: tr("Stop"), options: [.destructive])
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.alarmCategory, actions: [snooze, stop], intentIdentifiers: [])])
    }

    @discardableResult
    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func isAuthorized() async -> Bool {
        let s = await center.notificationSettings()
        return s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
    }

    // MARK: Scheduling

    func schedule(id: String, title: String, body: String, at date: Date, sound: UNNotificationSound = .default,
                  category: String? = nil, userInfo: [String: Any] = [:], timeSensitive: Bool = false) {
        let interval = date.timeIntervalSinceNow
        guard interval > 0.5 else { return }
        let content = content(title, body, sound, category, userInfo, timeSensitive)
        add(id, content, UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false))
    }

    func scheduleCalendar(id: String, title: String, body: String, components: DateComponents, repeats: Bool,
                          sound: UNNotificationSound = .default, category: String? = nil, userInfo: [String: Any] = [:], timeSensitive: Bool = false) {
        add(id, content(title, body, sound, category, userInfo, timeSensitive), UNCalendarNotificationTrigger(dateMatching: components, repeats: repeats))
    }

    func cancel(_ ids: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// Cancels every pending notification whose identifier starts with `prefix`.
    func cancel(prefix: String) async {
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
    }

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    private func content(_ title: String, _ body: String, _ sound: UNNotificationSound, _ category: String?, _ info: [String: Any], _ timeSensitive: Bool) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = tr(title)
        c.body = tr(body)
        c.sound = sound
        c.userInfo = info
        if let category { c.categoryIdentifier = category }
        if timeSensitive { c.interruptionLevel = .timeSensitive }
        return c
    }

    private func add(_ id: String, _ content: UNNotificationContent, _ trigger: UNNotificationTrigger) {
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    // MARK: Alarms

    /// Schedules (or, when disabled, cancels) an alarm. Repeating alarms get one weekly trigger per chosen day.
    /// Returns the next ring time, or nil when it is off.
    @discardableResult
    func schedule(alarm a: AlarmItem) async -> CivilDateTime? {
        await cancel(prefix: "alarm-\(a.uid)")
        cancel(["snooze-\(a.uid)"])
        guard a.enabled else { return nil }
        let title = a.label.isEmpty ? "Alarm" : a.label
        let body = ClockTime(a.hour, a.minute).formatted(use24h: false)
        let info: [String: Any] = ["alarm": a.uid, "snooze": a.snoozeMinutes]
        let days = AlarmMath.daysOf(a.days)
        if days.isEmpty {
            let next = AlarmMath.next(hour: a.hour, minute: a.minute, mask: 0, now: .now())
            schedule(id: "alarm-\(a.uid)", title: title, body: body, at: next.date(), sound: .defaultRingtone, category: Self.alarmCategory, userInfo: info, timeSensitive: true)
        } else {
            for iso in days {
                // Calendar weekday: 1 = Sunday … 7 = Saturday; ISO: 1 = Monday … 7 = Sunday.
                let weekday = iso % 7 + 1
                scheduleCalendar(id: "alarm-\(a.uid)-\(iso)", title: title, body: body,
                                 components: DateComponents(hour: a.hour, minute: a.minute, weekday: weekday), repeats: true,
                                 sound: .defaultRingtone, category: Self.alarmCategory, userInfo: info, timeSensitive: true)
            }
        }
        return AlarmMath.next(hour: a.hour, minute: a.minute, mask: a.days, now: .now())
    }

    func snooze(alarmUid: String, minutes: Int, title: String, body: String) {
        schedule(id: "snooze-\(alarmUid)", title: title, body: body, at: Date().addingTimeInterval(TimeInterval(minutes * 60)),
                 sound: .defaultRingtone, category: Self.alarmCategory, userInfo: ["alarm": alarmUid, "snooze": minutes], timeSensitive: true)
    }

    // MARK: Yearly and one-off reminders (9 am)

    func sync(reminder spec: ReminderSpec?, key: String) {
        cancel([key])
        guard let spec else { return }
        if spec.yearly {
            scheduleCalendar(id: key, title: spec.title, body: spec.text,
                             components: DateComponents(month: spec.at.date.month, day: spec.at.date.day, hour: spec.at.time.hour, minute: spec.at.time.minute),
                             repeats: true)
        } else {
            schedule(id: key, title: spec.title, body: spec.text, at: spec.at.date())
        }
    }

    // MARK: Delegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let id = notification.request.identifier
        await MainActor.run { onDelivered?(id) }
        return [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let id = response.notification.request.identifier
        let title = response.notification.request.content.title
        let body = response.notification.request.content.body
        await MainActor.run {
            onDelivered?(id)
            if response.actionIdentifier == "SNOOZE", let uid = info["alarm"] as? String {
                let minutes = info["snooze"] as? Int ?? 10
                snooze(alarmUid: uid, minutes: minutes, title: title, body: body)
                onSnooze?(uid, minutes)
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        MainActor.assumeIsolated { Notifier.shared.configure() }
        return true
    }
}
