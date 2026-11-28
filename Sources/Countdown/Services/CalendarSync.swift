import AppKit
@preconcurrency import EventKit
import Foundation
import Observation
import CountdownCore

/// Optional Apple Calendar import. Nothing touches EventKit until the user turns
/// sync on, and access is requested at that moment only.
@MainActor
@Observable
final class CalendarSync {
    enum Access: Equatable { case notRequested, granted, denied, restricted }

    struct CalendarInfo: Identifiable, Hashable {
        let id: String
        let title: String
        let source: String
        let color: NSColor
    }

    private(set) var access: Access = .notRequested
    private(set) var calendars: [CalendarInfo] = []
    private(set) var lastSync: Date?
    private(set) var isSyncing = false

    @ObservationIgnored private var store: EKEventStore?
    @ObservationIgnored private var changeObserver: Task<Void, Never>?
    @ObservationIgnored private weak var countdown: CountdownStore?

    init() {
        access = Self.currentAccess()
    }

    static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .denied: .denied
        case .restricted, .writeOnly: .restricted
        case .notDetermined: .notRequested
        @unknown default: .notRequested
        }
    }

    /// Called at launch. Resumes syncing only if the user enabled it earlier and access is still granted.
    func attach(to countdown: CountdownStore) {
        self.countdown = countdown
        if countdown.settings.calendarSyncEnabled, Self.currentAccess() == .granted {
            start()
        }
    }

    /// The user flipped the toggle on. Requests access, then syncs.
    func enable() async -> Bool {
        let eventStore = store ?? EKEventStore()
        do {
            let granted = try await eventStore.requestFullAccessToEvents()
            access = granted ? .granted : .denied
        } catch {
            access = .denied
        }
        guard access == .granted else { return false }
        store = eventStore
        start()
        return true
    }

    func disable(removeImported: Bool) {
        changeObserver?.cancel()
        changeObserver = nil
        store = nil
        calendars = []
        if removeImported, let countdown {
            let ids = Set(countdown.events.filter { $0.calendarItemID != nil }.map(\.id))
            countdown.upsert([], removingIDs: ids)
        }
    }

    private func start() {
        if store == nil { store = EKEventStore() }
        loadCalendars()
        sync()
        guard changeObserver == nil else { return }
        changeObserver = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .EKEventStoreChanged).map({ _ in () }) {
                self?.loadCalendars()
                self?.sync()
            }
        }
    }

    private func loadCalendars() {
        guard let store else { return }
        calendars = store.calendars(for: .event)
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, source: $0.source?.title ?? "", color: $0.color) }
            .sorted { ($0.source, $0.title) < ($1.source, $1.title) }
    }

    /// Imports upcoming events from the selected calendars and removes imported
    /// events that disappeared upstream. User edits to emoji, color, pin and
    /// reminders survive a re-sync; title and time follow the calendar.
    func sync() {
        guard let store, let countdown, access == .granted else { return }
        isSyncing = true
        defer { isSyncing = false; lastSync = .now }

        let settings = countdown.settings
        let selected = store.calendars(for: .event).filter { settings.selectedCalendarIDs.contains($0.calendarIdentifier) }
        let existingImported = countdown.events.filter { $0.calendarItemID != nil }
        let byKey = Dictionary(existingImported.map { ($0.calendarItemID!, $0) }, uniquingKeysWith: { a, _ in a })

        guard !selected.isEmpty else {
            countdown.upsert([], removingIDs: Set(existingImported.map(\.id)))
            return
        }

        let start = Date.now
        let end = Calendar.current.date(byAdding: .day, value: max(1, settings.calendarLookaheadDays), to: start) ?? start
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: selected)
        let ekEvents = store.events(matching: predicate)

        var incoming: [CountdownEvent] = []
        var seen = Set<String>()
        for ek in ekEvents {
            guard let startDate = ek.startDate else { continue }
            // Recurring calendar events share an identifier, so key by identifier + start.
            let key = "\(ek.calendarItemIdentifier)|\(Int(startDate.timeIntervalSince1970))"
            guard seen.insert(key).inserted else { continue }
            let tz = ek.timeZone?.identifier ?? TimeZone.current.identifier
            if var e = byKey[key] {
                let title = ek.title ?? e.title
                if e.title != title || e.targetDate != startDate || e.isAllDay != ek.isAllDay || e.timeZoneID != tz {
                    e.title = title
                    e.targetDate = startDate
                    e.isAllDay = ek.isAllDay
                    e.timeZoneID = tz
                    e.updatedAt = .now
                    incoming.append(e)
                }
            } else {
                incoming.append(CountdownEvent(
                    title: ek.title?.isEmpty == false ? ek.title! : "Untitled event",
                    emoji: "🗓️",
                    targetDate: startDate,
                    isAllDay: ek.isAllDay,
                    timeZoneID: tz,
                    colorHex: ek.calendar.map { Color.hex(from: $0.color) } ?? "#0A84FF",
                    notes: ek.notes ?? "",
                    showInMenuBar: true,
                    reminders: settings.defaultReminderMinutes.map(ReminderOffset.init(minutesBefore:)),
                    calendarItemID: key))
            }
        }
        // Remove imports that vanished upstream, but keep ones that are now in the past
        // (they naturally fall out of the lookahead window).
        let removed = existingImported.filter { !seen.contains($0.calendarItemID!) && $0.targetDate >= start }
        countdown.upsert(incoming, removingIDs: Set(removed.map(\.id)))
    }

    static func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }
}

import SwiftUI

extension Color {
    static func hex(from nsColor: NSColor) -> String {
        guard let c = nsColor.usingColorSpace(.sRGB) else { return "#0A84FF" }
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}
