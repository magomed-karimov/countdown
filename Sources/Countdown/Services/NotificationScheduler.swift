import AppKit
import Foundation
import Observation
@preconcurrency import UserNotifications
import CountdownCore

/// Abstraction over UNUserNotificationCenter so reconciliation is testable.
@MainActor
protocol NotificationCenterClient: AnyObject {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization() async throws -> Bool
    func pendingIdentifiers() async -> [String]
    func add(_ planned: PlannedNotification) async throws
    func removePending(_ ids: [String])
}

@MainActor
final class SystemNotificationCenter: NotificationCenterClient {
    private var center: UNUserNotificationCenter { .current() }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func requestAuthorization() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound])
    }

    func pendingIdentifiers() async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier)
    }

    func add(_ p: PlannedNotification) async throws {
        let content = UNMutableNotificationContent()
        content.title = p.title
        content.body = p.body
        content.sound = .default
        content.threadIdentifier = p.eventID.uuidString
        content.userInfo = ["eventID": p.eventID.uuidString]
        let comps = Calendar(identifier: .gregorian).dateComponents(in: .current, from: p.fireDate)
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: DateComponents(calendar: comps.calendar, timeZone: comps.timeZone,
                                         year: comps.year, month: comps.month, day: comps.day,
                                         hour: comps.hour, minute: comps.minute, second: comps.second),
            repeats: false)
        try await center.add(UNNotificationRequest(identifier: p.id, content: content, trigger: trigger))
    }

    func removePending(_ ids: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }
}

/// Keeps pending notifications in line with the plan. Only the difference is
/// added or removed, and identifiers are deterministic, so a reminder is never
/// scheduled twice.
@MainActor
@Observable
final class NotificationScheduler {
    enum Permission: Equatable { case unknown, notDetermined, allowed, denied }

    private(set) var permission: Permission = .unknown
    private(set) var pendingCount = 0

    @ObservationIgnored private let client: NotificationCenterClient
    @ObservationIgnored private var now: () -> Date

    init(client: NotificationCenterClient = SystemNotificationCenter(), now: @escaping () -> Date = { .now }) {
        self.client = client
        self.now = now
    }

    func refreshPermission() async {
        permission = switch await client.authorizationStatus() {
        case .authorized, .provisional: .allowed
        case .denied: .denied
        case .notDetermined: .notDetermined
        default: .allowed
        }
    }

    /// Asks only when there is something to remind about; never re-asks after a denial.
    func requestPermissionIfNeeded() async -> Bool {
        await refreshPermission()
        switch permission {
        case .allowed: return true
        case .denied: return false
        case .notDetermined, .unknown:
            let granted = (try? await client.requestAuthorization()) ?? false
            await refreshPermission()
            return granted
        }
    }

    func reconcile(events: [CountdownEvent], enabled: Bool) async {
        let plan = enabled ? NotificationPlanner.plan(for: events, now: now()) : []
        let pending = await client.pendingIdentifiers().filter { $0.hasPrefix(NotificationPlanner.identifierPrefix) }

        if !plan.isEmpty {
            guard await requestPermissionIfNeeded() else {
                // Denied: drop anything stale and stop quietly; Settings shows how to fix it.
                client.removePending(pending)
                pendingCount = 0
                return
            }
        }

        let wanted = Set(plan.map(\.id))
        let existing = Set(pending)
        let stale = existing.subtracting(wanted)
        if !stale.isEmpty { client.removePending(Array(stale)) }
        for p in plan where !existing.contains(p.id) {
            try? await client.add(p)
        }
        pendingCount = wanted.count
    }

    func removeAll() {
        Task {
            let pending = await client.pendingIdentifiers().filter { $0.hasPrefix(NotificationPlanner.identifierPrefix) }
            client.removePending(pending)
            pendingCount = 0
        }
    }

    static func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
