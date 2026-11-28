import AppKit
import Foundation
import Observation
import SwiftData
import CountdownCore

/// Owns the SwiftData context and keeps an in-memory snapshot of events as value
/// types. All mutations go through here so persistence, notifications and the
/// menu-bar selection stay in sync.
@MainActor
@Observable
final class CountdownStore {
    private(set) var events: [CountdownEvent] = []
    private(set) var lastError: String?

    let settings: AppSettings
    let notifications: NotificationScheduler

    /// The store owns its container: a ModelContext whose container is
    /// deallocated traps on the next fetch.
    @ObservationIgnored let container: ModelContainer
    @ObservationIgnored let context: ModelContext
    @ObservationIgnored private var rescheduleTask: Task<Void, Never>?
    /// Called after any change to events or settings.
    @ObservationIgnored var onChange: (() -> Void)?

    init(container: ModelContainer, notifications: NotificationScheduler) {
        self.container = container
        self.context = container.mainContext
        self.notifications = notifications
        self.settings = Self.loadSettings(context: container.mainContext)
        reload()
        applyAppearance()
    }

    // MARK: Loading

    private static func loadSettings(context: ModelContext) -> AppSettings {
        if let existing = try? context.fetch(FetchDescriptor<AppSettings>()).first { return existing }
        let s = AppSettings()
        context.insert(s)
        try? context.save()
        return s
    }

    func reload() {
        do {
            let records = try context.fetch(FetchDescriptor<EventRecord>(sortBy: [SortDescriptor(\.targetDate)]))
            events = records.map(\.value)
            onChange?()
        } catch {
            lastError = "Couldn’t load events: \(error.localizedDescription)"
        }
    }

    // MARK: Derived

    func menuBarSelection(now: Date) -> EventOccurrence? {
        EventSelector.menuBarSelection(from: events, now: now)
    }

    func groups(now: Date) -> EventGroups {
        EventSelector.groups(from: events, now: now, calendarTimeZone: .current)
    }

    func event(id: UUID) -> CountdownEvent? { events.first { $0.id == id } }

    // MARK: Mutations

    func newEventDraft(now: Date = .now) -> CountdownEvent {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = settings.defaultTimeZone
        // Tomorrow at 09:00 in the default zone is a sensible starting point.
        let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now
        let nine = cal.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        return CountdownEvent(
            title: "", emoji: "🎉", targetDate: nine,
            timeZoneID: settings.defaultTimeZoneID,
            reminders: settings.defaultReminderMinutes.map(ReminderOffset.init(minutesBefore:)),
            createdAt: now, updatedAt: now)
    }

    /// Inserts or updates. Returns false (and sets `lastError`) for invalid input.
    @discardableResult
    func save(_ event: CountdownEvent) -> Bool {
        var e = event
        e.title = e.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard e.isValid else {
            lastError = "Please give the event a title and a valid date and time zone."
            return false
        }
        e.updatedAt = .now
        if let record = record(id: e.id) {
            record.apply(e)
        } else {
            context.insert(EventRecord(e))
        }
        return commit()
    }

    func duplicate(_ id: UUID) {
        guard let e = event(id: id) else { return }
        context.insert(EventRecord(e.duplicated()))
        commit()
    }

    func togglePin(_ id: UUID) {
        guard var e = event(id: id) else { return }
        e.isPinned.toggle()
        if e.isPinned { e.showInMenuBar = true; e.isArchived = false }
        save(e)
    }

    func setArchived(_ id: UUID, _ archived: Bool) {
        guard var e = event(id: id) else { return }
        e.isArchived = archived
        if archived { e.isPinned = false }
        save(e)
    }

    func delete(_ ids: some Sequence<UUID>) {
        for id in ids { if let r = record(id: id) { context.delete(r) } }
        commit()
    }

    func clearAll() {
        do {
            try context.delete(model: EventRecord.self)
        } catch {
            lastError = "Couldn’t clear data: \(error.localizedDescription)"
        }
        commit()
        notifications.removeAll()
    }

    /// Upserts events from Calendar sync or JSON import in one save.
    func upsert(_ incoming: [CountdownEvent], removingIDs: Set<UUID> = []) {
        for e in incoming {
            if let r = record(id: e.id) { r.apply(e) } else { context.insert(EventRecord(e)) }
        }
        for id in removingIDs { if let r = record(id: id) { context.delete(r) } }
        commit()
    }

    func dismissError() { lastError = nil }

    // MARK: Import / export

    func exportJSON() throws -> Data { try EventTransfer.export(events) }

    @discardableResult
    func importJSON(_ data: Data) throws -> Int {
        let incoming = try EventTransfer.import(data).filter(\.isValid)
        let merged = EventTransfer.merge(existing: events, incoming: incoming).toInsertOrUpdate
        upsert(merged)
        return merged.count
    }

    // MARK: Settings side effects

    func settingsChanged() {
        try? context.save()
        onChange?()
        applyAppearance()
        scheduleNotifications()
    }

    func applyAppearance() {
        switch settings.appearance {
        case .system: NSApp?.appearance = nil
        case .light: NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }

    // MARK: Private

    private func record(id: UUID) -> EventRecord? {
        var d = FetchDescriptor<EventRecord>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    @discardableResult
    private func commit() -> Bool {
        do {
            try context.save()
            reload()
            scheduleNotifications()
            return true
        } catch {
            context.rollback()
            reload()
            lastError = "Couldn’t save: \(error.localizedDescription)"
            return false
        }
    }

    /// Debounced so bulk edits (calendar sync, import) reschedule once.
    func scheduleNotifications() {
        rescheduleTask?.cancel()
        let snapshot = events
        let enabled = settings.notificationsEnabled
        rescheduleTask = Task { [notifications] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await notifications.reconcile(events: snapshot, enabled: enabled)
        }
    }
}
