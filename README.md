# Countdown

A small, native macOS menu-bar app that shows how long until your next event, right next to the clock.

`🎂 6d 4h` · `🚀 5h 32m` · `✈️ 42m` · `Today` · `3d ago`

Built with Swift 6, SwiftUI (`MenuBarExtra`), SwiftData, EventKit and UserNotifications. No third-party dependencies. MIT licensed.

<p>
  <img src="docs/screenshots/menubar-dark.png" width="440" alt="Illustration: the menu-bar pill in four event colors; the app shows one at a time">
</p>
<p>
  <img src="docs/screenshots/popover-light.png" width="300" alt="Menu-bar popover in light mode">
  <img src="docs/screenshots/popover-dark.png" width="300" alt="Menu-bar popover in dark mode">
</p>
<p>
  <img src="docs/screenshots/gallery-dark.png" width="620" alt="Main window gallery of event cards">
</p>

## Features

- **Menu-bar pill** for your next event: its title and countdown in a pill tinted with the event's color, filled with the time left and draining as it gets closer (text stays at 4.5:1 contrast on any color). A minimal emoji + countdown style is in Settings. It updates on each minute boundary and right after sleep, clock or time-zone changes. The nearest upcoming event is shown by default; **pin** an event to always show it.
- **Compact formats**: `86d` (more than 7 days), `6d 4h` (7 days or fewer), `5h 32m` (under 24 h), `42m` (under 1 h), `Today` (all-day events on their day, or events that already started today), `3d ago` (past). There are also *Detailed* and *Custom* templates (`{d}d {h}h {m}m`).
- **Takes turns**: with several upcoming events, the menu-bar pill switches between them in place every 10 seconds (5–60 s, or off). Pinned events take turns among themselves. Rotation pauses while the popover is open, the screen is asleep or VoiceOver is on.
- **Quick date entry**: type “next Friday 7pm”, “in 3 weeks” or “Dec 25”, tap a chip (Tomorrow, This weekend, Next week, In a month…), or open a full calendar; time is a separate field.
- **Recurring events**: daily, weekly, monthly or yearly, every *N* units. Each occurrence is computed from the original date in the event's own time zone, so the wall-clock time stays the same across DST. Jan 31 → Feb 28 → Mar 31, and Feb 29 → Feb 28 in non-leap years.
- **Days since** mode for anniversaries and milestones.
- **Popover**: the next event with a progress bar, a list of upcoming events, a short list of past events, and quick actions (add, edit, pin, duplicate, archive, delete, open window, settings, quit).
- **Main window**: Upcoming / Today / Past / All / Archived / Settings, with search, filter, sort, multi-select, duplicate and delete.
- **Apple Calendar import** (optional): you choose the calendars, and imports update when Calendar changes. Access is requested only when you turn the option on.
- **Reminders**: at the event time, 1 day before, 1 week before, or custom offsets. Reminder identifiers are deterministic, so a reminder is never duplicated.
- **Settings** (tabbed, native checkboxes): launch at login (also in the popover's ⚙ menu), menu-bar display, format, default time zone, appearance, notifications, calendar sync, JSON export/import, and clear all data (with confirmation).
- **Colored event cards** with large rounded numbers and a small bar that drains as the event gets closer (also under each countdown in the lists). Each card color is darkened just enough to keep white text at WCAG 4.5:1 or better, whatever color you pick.
- **Accessible**: the menu-bar item's title is the live countdown, so VoiceOver reads it; VoiceOver labels ("Trip, in 5 hours, 32 minutes"), full keyboard use (⌘N, ⌘O, ⌘,, ⌘Q, ⌫), Dynamic Type-friendly text styles, and system colors in light and dark mode.

## Requirements

- macOS 14 Sonoma or later
- Xcode 16 or later (Swift 6). The Command Line Tools alone are not enough, because they don't include the SwiftData and Swift Testing macro plugins.

## Build and run

### Option A: Swift package + script (no project generation)

```bash
git clone https://gitlab.com/hello1530/countdown.git
cd countdown
swift test                         # unit + integration tests
SNAPSHOT_DIR=/tmp/shots swift test --filter Snapshot   # render every screen to PNG (light + dark)
scripts/e2e.sh                     # end-to-end smoke tests on the real app bundle (needs Accessibility permission)
scripts/build-app.sh --install     # builds Countdown.app, copies to /Applications, launches it
```

The script builds into `~/Library/Caches/countdown-build` (override with `COUNTDOWN_BUILD_DIR`) and ad-hoc signs the app. To sign with your own identity, set `SIGN_ID="Developer ID Application: …"`.

### Option B: Xcode project

```bash
brew install xcodegen
xcodegen                     # generates Countdown.xcodeproj from project.yml
open Countdown.xcodeproj
```

Select the **Countdown** scheme, set your team under *Signing & Capabilities*, and press ⌘R. Run tests with ⌘U.

You can also open `Package.swift` directly in Xcode to edit the code and run the tests. Use Option A or B to get a real `.app` bundle with the Info.plist keys applied, which notifications and login items need.

## Permissions

| Permission | When it's asked | Why |
|---|---|---|
| **Calendars** (`NSCalendarsFullAccessUsageDescription`) | Only when you turn on *Import events from Calendar* | To read upcoming events from the calendars you pick |
| **Notifications** | Only when an event has a reminder | To deliver reminders |
| **Login item** (`SMAppService`) | When you turn on *Launch at login* | May need approval in System Settings › General › Login Items |

If you deny a permission, the app keeps working and Settings shows a button that opens the right System Settings pane. The app is sandboxed, with the `calendars` and `user-selected files` entitlements, and it makes no network connections.

## Project layout

```
Package.swift
project.yml                      XcodeGen spec (app + framework + tests)
Support/                         Info.plist, entitlements, AppIcon.icns
Sources/CountdownCore/           Pure logic, fully unit tested
  CountdownEvent.swift           Event value type, reminders, validation
  Recurrence.swift               RecurrenceRule + RecurrenceEngine (TZ/DST-safe)
  CountdownFormatter.swift       Compact / detailed / custom / VoiceOver strings
  EventSelector.swift            Menu-bar selection, groups, progress, minute ticker
  EventQuery.swift               Search, filter, sort, duplicate
  NotificationPlanner.swift      Deterministic reminder plan (≤ 64 pending)
  EventTransfer.swift            Versioned JSON export/import + merge
Sources/Countdown/
  App/CountdownApp.swift         @main, MenuBarExtra, Window, Settings scenes
  Models/                        SwiftData @Model EventRecord, AppSettings
  Store/CountdownStore.swift     @MainActor store: CRUD, pin, archive, import/export
  Services/                      MinuteClock, NotificationScheduler, CalendarSync, LaunchAtLogin
  Views/                         Popover, main window, editor, settings, components
Tests/CountdownCoreTests/        Formatter, recurrence, time zones/DST, selection, queries, transfer
Tests/CountdownAppTests/         SwiftData mapping, notification reconcile, integration (in-memory SwiftData store)
scripts/build-app.sh             Build, sign, install
scripts/e2e.sh                   Launches throwaway in-memory instances with fixture data
scripts/make-icon.swift          Regenerates the app icon
```

## Design notes

- **Efficient updates.** `MinuteClock` sleeps until the next `:00` with a small tolerance and publishes `now`. Only views that read `now` re-render, about once a minute.
- **Value types at the core.** SwiftData records map to a `CountdownEvent` struct. Formatting, recurrence and selection are plain functions of `(events, now)`, which keeps them deterministic and easy to test.
- **Recurrence math** always computes `anchor + n × interval` with a `Calendar` set to the event's time zone, so it never steps from the previous result. That prevents drift at month ends and keeps the time across DST. A local time skipped by spring-forward moves to the next valid time.
- **Notifications** are reconciled as a diff: stale requests are removed and only missing ones are added. Identifiers combine the event, the occurrence and the offset.

## License

MIT. See [LICENSE](LICENSE).
