import AppKit
import SwiftData
import SwiftUI
import Testing
@testable import Countdown
@testable import CountdownCore

/// Renders the real views offscreen to PNGs for visual review.
/// Runs only when SNAPSHOT_DIR is set:  SNAPSHOT_DIR=/tmp/shots swift test --filter Snapshot
@Suite("Snapshots", .serialized, .enabled(if: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] != nil))
@MainActor
struct SnapshotTests {
    let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] ?? NSTemporaryDirectory())

    func makeEnvironment() throws -> (CountdownStore, MinuteClock, Router, CalendarSync, LaunchAtLogin, NotificationScheduler) {
        _ = NSApplication.shared
        let schema = Schema([EventRecord.self, AppSettings.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let notifications = NotificationScheduler(client: FakeCenter())
        let store = CountdownStore(container: container, notifications: notifications)
        let now = Date.now
        let day = 86_400.0
        let samples: [CountdownEvent] = [
            CountdownEvent(title: "Trip to Lisbon", emoji: "✈️", targetDate: now + 6 * day + 4 * 3_600, colorHex: "#0A84FF",
                           startDate: now - 20 * day),
            CountdownEvent(title: "Mum’s birthday", emoji: "🎂", targetDate: now - 300 * day, recurrence: .yearly, colorHex: "#FF375F"),
            CountdownEvent(title: "Product launch", emoji: "🚀", targetDate: now + 86 * day, colorHex: "#5E5CE6"),
            CountdownEvent(title: "Dentist", emoji: "🦷", targetDate: now + 5 * 3_600 + 32 * 60, colorHex: "#30B0C7"),
            CountdownEvent(title: "Quit coffee", emoji: "☕️", targetDate: now - 42 * day, colorHex: "#FF9F0A", mode: .daysSince),
            CountdownEvent(title: "Conference talk", emoji: "🎤", targetDate: now - 3 * day, colorHex: "#30B94D"),
        ]
        for e in samples { store.save(e) }
        return (store, MinuteClock(), Router(), CalendarSync(), LaunchAtLogin(), notifications)
    }

    /// The size the menu-bar window would actually give this view: its minimum.
    func minimumSize<V: View>(_ view: V) -> CGSize {
        let hc = NSHostingController(rootView: view)
        _ = hc.view
        hc.view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        hc.view.layoutSubtreeIfNeeded()
        return hc.sizeThatFits(in: .zero)
    }

    func render<V: View>(_ view: V, size: CGSize, name: String) throws {
        for (scheme, suffix) in [(ColorScheme.light, "light"), (.dark, "dark")] {
            let host = NSHostingView(rootView: view.environment(\.colorScheme, scheme)
                .background(Color(nsColor: .windowBackgroundColor)))
            host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless],
                                  backing: .buffered, defer: false)
            window.appearance = host.appearance
            window.contentView = host
            host.frame = CGRect(origin: .zero, size: size)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            host.layoutSubtreeIfNeeded()
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])!
                .write(to: dir.appendingPathComponent("\(name)-\(suffix).png"))
        }
    }

    @Test func popover() throws {
        let (store, clock, router, _, _, _) = try makeEnvironment()
        try render(PopoverView().environment(store).environment(clock).environment(router)
                    .environment(LaunchAtLogin()).environment(RotationClock()),
                   size: minimumSize(PopoverView().environment(store).environment(clock).environment(router)
                    .environment(LaunchAtLogin()).environment(RotationClock())), name: "popover")
    }

    @Test func mainWindow() throws {
        let (store, clock, router, cal, login, notes) = try makeEnvironment()
        try render(MainWindowView().environment(store).environment(clock).environment(router)
                    .environment(cal).environment(login).environment(notes),
                   size: CGSize(width: 900, height: 600), name: "main")
    }

    @Test func menuBar() throws {
        _ = NSApplication.shared
        // One menu-bar item per strip (the app only ever shows one), in a few event colors.
        let samples: [(String, String, Double, String)] = [
            ("Anna’s recital", "4h 30m", 0.35, "#30B94D"),
            ("Trip to Lisbon", "6d 4h", 0.24, "#0A84FF"),
            ("Mum’s birthday", "65d", 0.82, "#FF375F"),
            ("Product launch", "86d", 0.95, "#5E5CE6"),
        ]
        let strips = VStack(spacing: 6) {
            ForEach(samples, id: \.0) { s in
                HStack(spacing: 14) {
                    Spacer()
                    Image(systemName: "wifi")
                    MenuBarPillLabel(title: s.0, countdown: s.1, remaining: s.2, colorHex: s.3)
                    Text("Sat 28 Nov  11:52")
                }
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 12)
                .frame(height: 24)
                .background(.bar)
            }
        }
        try render(strips, size: CGSize(width: 440, height: 4 * 24 + 3 * 6), name: "menubar")
        let minimal = HStack(spacing: 14) {
            Spacer()
            Image(systemName: "wifi")
            MenuBarItemLabel(text: "✈️ 6d 4h", remaining: 0.24)
            Text("Sat 28 Nov  11:52")
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(.bar)
        try render(minimal, size: CGSize(width: 440, height: 24), name: "menubar-minimal")
    }

    @Test func gallery() throws {
        let (store, clock, router, _, _, _) = try makeEnvironment()
        try render(NavigationStack { EventListView(section: .all) }.frame(maxWidth: .infinity, maxHeight: .infinity).environment(store).environment(clock).environment(router),
                   size: CGSize(width: 760, height: 640), name: "gallery")
    }

    @Test func emptyPopover() throws {
        _ = NSApplication.shared
        let container = try ModelContainer(for: Schema([EventRecord.self, AppSettings.self]),
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = CountdownStore(container: container, notifications: NotificationScheduler(client: FakeCenter()))
        try render(PopoverView().environment(store).environment(MinuteClock()).environment(Router())
                    .environment(LaunchAtLogin()).environment(RotationClock()),
                   size: CGSize(width: 340, height: 300), name: "popover-empty")
    }

    @Test func editor() throws {
        let (store, _, _, _, _, _) = try makeEnvironment()
        var draft = store.events.first { $0.title == "Trip to Lisbon" }!
        draft.reminders = [.oneDayBefore]
        try render(EventEditorView(draft: draft).environment(store), size: CGSize(width: 460, height: 700), name: "editor")
    }

    @Test func settings() throws {
        let (store, _, _, cal, login, notes) = try makeEnvironment()
        try render(SettingsView(style: .tabs).environment(store).environment(cal).environment(login).environment(notes),
                   size: CGSize(width: 520, height: 420), name: "settings")
    }
}
