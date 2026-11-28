import AppKit
import SwiftData
import SwiftUI
import CountdownCore

/// Shared app services, created once at launch on the main actor.
@MainActor
final class AppEnvironment {
    let container: ModelContainer
    let clock = MinuteClock()
    let rotation = RotationClock()
    let notifications = NotificationScheduler()
    let calendar = CalendarSync()
    let launchAtLogin = LaunchAtLogin()
    let store: CountdownStore
    let router = Router()

    init() {
        let schema = Schema([EventRecord.self, AppSettings.self])
        let inMemory = ProcessInfo.processInfo.arguments.contains("--in-memory")
        let config = ModelConfiguration("Countdown", schema: schema, isStoredInMemoryOnly: inMemory)
        do {
            container = try ModelContainer(for: schema, configurations: config)
        } catch {
            // A corrupt store must not brick the app: fall back to memory and tell the user.
            container = try! ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            NSLog("Countdown: persistent store failed, using memory: \(error)")
        }
        store = CountdownStore(container: container, notifications: notifications)
        // Test hook for E2E runs: seed fixture events, only into a throwaway in-memory store.
        let args = ProcessInfo.processInfo.arguments
        if inMemory, let i = args.firstIndex(of: "--seed-base64"), i + 1 < args.count,
           let data = Data(base64Encoded: args[i + 1]) {
            _ = try? store.importJSON(data)
        }
        if inMemory, let i = args.firstIndex(of: "--menubar-style"), i + 1 < args.count,
           let style = MenuBarStylePreference(rawValue: args[i + 1]) {
            store.settings.menuBarStyle = style
        }
        calendar.attach(to: store)
        rotation.attach(to: store)
        store.onChange = { [rotation] in rotation.wake() }
        Task { [store, notifications] in
            await notifications.refreshPermission()
            store.scheduleNotifications()
        }
    }
}

/// Lightweight navigation state shared by the popover and main window.
@MainActor
@Observable
final class Router {
    var section: SidebarSection = .upcoming
    var editing: CountdownEvent?
    var pendingDeletion: CountdownEvent?
}

@main
struct CountdownApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let env = AppEnvironment()

    /// Menu-bar text, or nil when the icon should show instead. Read in `body`,
    /// so the scene updates each minute (MinuteClock) and on every event change.
    /// The event the menu bar shows: rotates every few seconds when enabled.
    private var menuBarSelection: EventOccurrence? {
        let settings = env.store.settings
        return MenuBarRotation.current(from: env.store.events, now: env.clock.now,
                                       slotDate: env.rotation.slotDate, interval: settings.rotationInterval)
            .map { EventOccurrence(event: $0.event, occurrence: $0.event.occurrence(onOrAfter: env.clock.now)) }
    }

    private var menuBarText: String? {
        let settings = env.store.settings
        guard settings.showCountdownInMenuBar else { return nil }
        let now = env.clock.now
        return MenuBarText.make(menuBarSelection, now: now,
                                style: settings.countdownStyle, showEmoji: settings.showEmojiInMenuBar)
    }

    /// While events take turns, every pill gets the widest one's width so the
    /// other menu-bar icons don't shift every few seconds.
    private var rotatingPillWidth: CGFloat? {
        let settings = env.store.settings
        guard settings.rotationInterval != nil else { return nil }
        let now = env.clock.now
        let list = MenuBarRotation.candidates(from: env.store.events, now: now)
        guard list.count > 1 else { return nil }
        return list.map {
            MenuBarPillImage.naturalWidth(title: MenuBarText.pillTitle($0.event.title),
                                          countdown: $0.label(now: now, style: settings.countdownStyle))
        }.max()
    }

    /// Same idea for the minimal style: the widest rotating text.
    private var rotatingTextWidth: CGFloat? {
        let settings = env.store.settings
        guard settings.rotationInterval != nil else { return nil }
        let now = env.clock.now
        let list = MenuBarRotation.candidates(from: env.store.events, now: now)
        guard list.count > 1 else { return nil }
        return list.compactMap {
            MenuBarText.make($0, now: now, style: settings.countdownStyle, showEmoji: settings.showEmojiInMenuBar)
        }.map(MenuBarItemLabel.textWidth).max()
    }

    /// Time left for the menu-bar mini bar, or nil to hide it.
    private var menuBarRemaining: Double? {
        let settings = env.store.settings
        guard settings.showCountdownInMenuBar, settings.showProgressInMenuBar else { return nil }
        let now = env.clock.now
        return MenuBarText.remaining(menuBarSelection, now: now)
    }

    private func popover() -> some View {
        PopoverView()
            .environment(env.store)
            .environment(env.clock)
            .environment(env.router)
            .environment(env.launchAtLogin)
            .environment(env.rotation)
            .modelContainer(env.container)
    }

    var body: some Scene {
        // One accessibility label on the whole label view: VoiceOver reads the live
        // countdown as the item's title, not just the app name.
        let text = menuBarText
        let remaining = menuBarRemaining
        let selection = menuBarSelection
        let settings = env.store.settings
        MenuBarExtra(isInserted: .constant(text != nil)) { popover() } label: {
            if settings.menuBarStyle == .pill, let selection {
                MenuBarPillLabel(title: MenuBarText.pillTitle(selection.event.title),
                                 countdown: selection.label(now: env.clock.now, style: settings.countdownStyle),
                                 remaining: remaining,
                                 colorHex: selection.event.colorHex,
                                 minWidth: rotatingPillWidth)
            } else {
                MenuBarItemLabel(text: text ?? "", remaining: remaining, minTextWidth: rotatingTextWidth)
            }
        }
        .menuBarExtraStyle(.window)
        // Shown when there's nothing to count down to, or the countdown text is turned off.
        // Explicit label: otherwise VoiceOver reads the symbol's name ("Duration").
        MenuBarExtra(isInserted: .constant(text == nil)) { popover() } label: {
            Image(systemName: "hourglass")
                .accessibilityLabel("Countdown")
        }
        .menuBarExtraStyle(.window)

        Window("Countdown", id: WindowID.main) {
            MainWindowView()
                .environment(env.store)
                .environment(env.clock)
                .environment(env.router)
                .environment(env.calendar)
                .environment(env.launchAtLogin)
                .environment(env.notifications)
                .modelContainer(env.container)
                .frame(minWidth: 760, minHeight: 480)
        }
        .defaultSize(width: 900, height: 600)
        .commands {
            CommandGroup(replacing: .newItem) {
                NewEventCommand(router: env.router, store: env.store)
            }
        }

        Settings {
            SettingsView(style: .tabs)
                .environment(env.store)
                .environment(env.calendar)
                .environment(env.launchAtLogin)
                .environment(env.notifications)
                .frame(width: 520)
        }
    }
}

enum WindowID {
    static let main = "main"
}

struct NewEventCommand: View {
    let router: Router
    let store: CountdownStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("New Event") {
            openWindow(id: WindowID.main)
            router.editing = store.newEventDraft()
            NSApp.activate(ignoringOtherApps: true)
        }
        .keyboardShortcut("n")
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu-bar app: stays an accessory (no Dock icon) even when run outside a bundle.
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
