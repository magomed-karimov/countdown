import AppKit
import SwiftData
import SwiftUI
import CountdownCore

/// Shared app services, created once at launch on the main actor.
@MainActor
final class AppEnvironment {
    let container: ModelContainer
    let clock = MinuteClock()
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
        calendar.attach(to: store)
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

    var body: some Scene {
        MenuBarExtra {
            PopoverView()
                .environment(env.store)
                .environment(env.clock)
                .environment(env.router)
                .modelContainer(env.container)
        } label: {
            MenuBarLabel()
                .environment(env.store)
                .environment(env.clock)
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
            SettingsView()
                .environment(env.store)
                .environment(env.calendar)
                .environment(env.launchAtLogin)
                .environment(env.notifications)
                .frame(width: 520, height: 560)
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
