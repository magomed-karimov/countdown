import Foundation
import SwiftData
import Testing
@testable import Countdown
@testable import CountdownCore

/// Integration tests: real SwiftData (in-memory) + CountdownStore + NotificationScheduler
/// with a fake notification center. No UI, no system permissions.
@Suite("Integration: store + SwiftData + notifications", .serialized)
@MainActor
struct IntegrationTests {
    let center: FakeCenter
    let store: CountdownStore

    init() throws {
        let schema = Schema([EventRecord.self, AppSettings.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        center = FakeCenter()
        store = CountdownStore(container: container, notifications: NotificationScheduler(client: center))
    }

    func event(_ title: String, inDays days: Double, pinned: Bool = false, reminders: [ReminderOffset] = []) -> CountdownEvent {
        CountdownEvent(title: title, targetDate: Date.now.addingTimeInterval(days * 86_400), timeZoneID: "UTC",
                       isPinned: pinned, reminders: reminders)
    }

    /// Waits for the store's debounced notification reconcile.
    func settle() async { try? await Task.sleep(for: .milliseconds(600)) }

    @Test func crudDrivesMenuBarSelection() throws {
        #expect(store.menuBarSelection(now: .now) == nil)
        let far = event("Far", inDays: 30)
        let near = event("Near", inDays: 2)
        #expect(store.save(far))
        #expect(store.save(near))
        #expect(store.menuBarSelection(now: .now)?.event.title == "Near")

        store.togglePin(far.id)
        #expect(store.menuBarSelection(now: .now)?.event.title == "Far")

        store.setArchived(far.id, true)
        #expect(store.event(id: far.id)?.isPinned == false)
        #expect(store.menuBarSelection(now: .now)?.event.title == "Near")

        store.duplicate(near.id)
        #expect(store.events.filter { $0.title == "Near copy" }.count == 1)

        store.delete([near.id])
        #expect(store.event(id: near.id) == nil)
        #expect(store.menuBarSelection(now: .now)?.event.title == "Near copy")

        // Persisted, not just cached: a fresh fetch sees the same rows.
        let rows = try store.context.fetch(FetchDescriptor<EventRecord>())
        #expect(Set(rows.map(\.id)) == Set(store.events.map(\.id)))
    }

    /// Exports keep millisecond precision; compare at that precision.
    static func millis(_ e: CountdownEvent) -> CountdownEvent {
        func r(_ d: Date) -> Date { Date(timeIntervalSince1970: (d.timeIntervalSince1970 * 1000).rounded() / 1000) }
        var x = e
        x.targetDate = r(x.targetDate); x.createdAt = r(x.createdAt); x.updatedAt = r(x.updatedAt)
        x.startDate = x.startDate.map(r)
        return x
    }

    @Test func invalidEventIsRejectedAndNothingIsSaved() {
        var bad = event("   ", inDays: 3)
        #expect(!store.save(bad))
        #expect(store.lastError != nil)
        #expect(store.events.isEmpty)
        bad.title = "Fine"
        bad.timeZoneID = "Nowhere/Land"
        #expect(!store.save(bad))
        #expect(store.events.isEmpty)
    }

    @Test func exportClearImportRestoresEverything() throws {
        store.save(event("A", inDays: 3, pinned: true, reminders: [.oneDayBefore]))
        store.save(event("B", inDays: 9))
        var since = event("C", inDays: -40)
        since.mode = .daysSince
        store.save(since)
        let before = store.events.sorted { $0.id.uuidString < $1.id.uuidString }

        let data = try store.exportJSON()
        store.clearAll()
        #expect(store.events.isEmpty)

        #expect(try store.importJSON(data) == 3)
        let after = store.events.sorted { $0.id.uuidString < $1.id.uuidString }
        #expect(after.map(Self.millis) == before.map(Self.millis))
        // Importing the same file again adds nothing.
        #expect(try store.importJSON(data) == 0)
        #expect(store.events.count == 3)
    }

    @Test func savingTwiceSchedulesNoDuplicateReminders() async {
        let e = event("Trip", inDays: 10, reminders: [.atTime, .oneDayBefore])
        store.save(e)
        await settle()
        store.save(e) // unchanged content, saved again
        await settle()
        let ours = center.pending.filter { $0.hasPrefix(NotificationPlanner.identifierPrefix) }
        #expect(ours.count == 2)
        #expect(Set(ours).count == 2)
    }

    @Test func clearAllRemovesScheduledReminders() async {
        store.save(event("Trip", inDays: 10, reminders: [.atTime]))
        await settle()
        #expect(!center.pending.isEmpty)
        store.clearAll()
        await settle()
        #expect(center.pending.filter { $0.hasPrefix(NotificationPlanner.identifierPrefix) }.isEmpty)
    }

    @Test func turningRemindersOffInSettingsUnschedulesThem() async {
        store.save(event("Trip", inDays: 10, reminders: [.atTime]))
        await settle()
        store.settings.notificationsEnabled = false
        store.settingsChanged()
        await settle()
        #expect(center.pending.isEmpty)
    }

    @Test func settingsPersistAsASingleRow() throws {
        store.settings.formatRaw = FormatPreference.detailed.rawValue
        store.settingsChanged()
        let rows = try store.context.fetch(FetchDescriptor<AppSettings>())
        #expect(rows.count == 1)
        #expect(rows.first?.format == .detailed)
        #expect(store.settings.countdownStyle == .detailed)
    }

    @Test func calendarImportUpsertIsIdempotent() {
        var imported = event("Standup", inDays: 1)
        imported.calendarItemID = "ek-1|1800000000"
        store.upsert([imported])
        store.upsert([imported])
        #expect(store.events.filter { $0.calendarItemID != nil }.count == 1)
        store.upsert([], removingIDs: [imported.id])
        #expect(store.events.isEmpty)
    }

    @Test func rotationSettingPersistsAndDrivesTheMenuBarSelection() throws {
        store.save(event("A", inDays: 1))
        store.save(event("B", inDays: 2))
        store.save(event("C", inDays: 3))
        let t0 = MenuBarRotation.slotStart(for: .now, interval: 10).addingTimeInterval(1)
        let shown = (0..<3).compactMap {
            MenuBarRotation.current(from: store.events, now: t0.addingTimeInterval(Double($0) * 10),
                                    interval: store.settings.rotationInterval)?.event.title
        }
        #expect(Set(shown) == ["A", "B", "C"])

        store.settings.rotateMenuBar = false
        store.settingsChanged()
        let rows = try store.context.fetch(FetchDescriptor<AppSettings>())
        #expect(rows.first?.rotateMenuBar == false)
        let fixed = (0..<3).compactMap {
            MenuBarRotation.current(from: store.events, now: t0.addingTimeInterval(Double($0) * 10),
                                    interval: store.settings.rotationInterval)?.event.title
        }
        #expect(fixed == ["A", "A", "A"])
    }

    @Test func typedDateIsSavedAndListed() {
        var e = event("Dinner", inDays: 30)
        let parsed = DateInput.parse("in 2 weeks", now: .now, timeZone: e.timeZone, keepingTimeOf: e.targetDate)!
        e.targetDate = parsed.date
        #expect(store.save(e))
        let saved = store.event(id: e.id)!
        #expect(abs(saved.targetDate.timeIntervalSince(parsed.date)) < 1)
        #expect(store.groups(now: .now).upcoming.contains { $0.id == e.id })
    }
}
