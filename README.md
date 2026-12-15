# Time Tools for iPhone

A native SwiftUI rewrite of the Android app Time Tools ([tgopinath/android-utility-portfolio](https://github.com/tgopinath/android-utility-portfolio), `apps/time-tools`). Same 15 tools, same logic and wording, with an Apple HIG look (lists and forms, sheets, wheel pickers, Dynamic Type, dark mode, VoiceOver) and Kolam design tokens (`Design/Kolam.swift`).

**Clocks & timers:** World Clock · Stopwatch · Multi Timer · Alarms · Pomodoro Timer
**Dates:** Birthday Reminder · Anniversary Reminder · Countdowns (+ Home Screen widget) · Calendar Planner · Age Milestones · Daily Streak Counter
**Planners:** Work Hours · Sleep Time · Travel Time · Meeting Planner

Like the Android app it has search, favourites, recents, History (tap an entry to reopen it), a 24-hour clock setting and "Delete all data". Everything is stored on the iPhone (SwiftData); no ads, no account, no tracking.

## How it maps to iOS
- Alarms, timers, Pomodoro and the 9 am birthday / anniversary / event reminders are **local notifications** (Android used AlarmManager and WorkManager). Alarms use the ringtone and have **Snooze** and **Stop** actions; repeating alarms use one weekly trigger per day. Stopwatch, timers and Pomodoro keep their end times, so they carry on when the app is closed.
- The **Countdown widget** is a WidgetKit extension (small and medium). You type the event and date in the widget's own settings (touch and hold → Edit Widget), so it needs no App Group and works with a free developer account.
- World clock and meeting planner use the system's IANA time zones (~400 cities plus aliases such as Mumbai, Bengaluru, San Francisco).

## Layout
```
TimeToolsCore/      Swift package with the logic (no UI) + XCTest suite ported from the Android tests
TimeTools/App       entry, tabs, home, History, Settings, SwiftData models, notifications, catalogue
TimeTools/Tools     the 15 tool screens
TimeTools/Design    Kolam tokens and shared components
CountdownWidget/    the Home Screen widget extension
```

## Test the logic (on a Mac, no Simulator)
```
cd TimeToolsCore && swift test
```

## Build
```
xcodebuild -project TimeTools.xcodeproj -scheme TimeTools -destination 'generic/platform=iOS Simulator' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
xcrun simctl install booted build/Build/Products/Debug-iphonesimulator/TimeTools.app
xcrun simctl launch booted com.gopinath.timetools
```
To run on an iPhone, open `TimeTools.xcodeproj`, choose your team for both targets (TimeTools and CountdownWidgetExtension), and run.

## Differences from Android
- iOS can't take over the lock screen with a full-screen alarm the way Android does, and notification alarms follow the Ring/Silent switch and Focus. The Alarms screen says so. (AlarmKit, iOS 26+, could make alarms ring through Silent in a later version.)
- The widget shows the countdown set in its own settings rather than the app's pinned countdown (sharing app data with a widget needs an App Group, which free developer accounts can't use).
- Android's exact-alarm and full-screen permission prompts don't exist on iOS; only notification permission is needed.
