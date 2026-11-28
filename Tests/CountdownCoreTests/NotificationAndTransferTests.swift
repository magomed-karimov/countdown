import Foundation
import Testing
@testable import CountdownCore

@Suite("NotificationPlanner")
struct NotificationPlannerTests {
    let now = date(2026, 3, 10, 9)

    @Test func plansOneRequestPerReminderWithStableIDs() {
        let e = makeEvent(target: date(2026, 3, 20, 9), reminders: [.atTime, .oneDayBefore, .oneWeekBefore])
        let plan = NotificationPlanner.plan(for: [e], now: now)
        #expect(plan.count == 3)
        #expect(plan.map(\.fireDate).sorted() == [date(2026, 3, 13, 9), date(2026, 3, 19, 9), date(2026, 3, 20, 9)])
        // Same input → same identifiers, so re-planning never duplicates.
        #expect(NotificationPlanner.plan(for: [e], now: now).map(\.id) == plan.map(\.id))
        #expect(Set(plan.map(\.id)).count == 3)
    }

    @Test func renamingOrChangingEmojiChangesTheIdentifier() {
        var e = makeEvent(title: "Trip", target: date(2026, 3, 20, 9), reminders: [.atTime])
        let before = NotificationPlanner.plan(for: [e], now: now).map(\.id)
        e.title = "Holiday"
        let renamed = NotificationPlanner.plan(for: [e], now: now)
        #expect(renamed.map(\.id) != before)
        #expect(renamed.first?.title.contains("Holiday") == true)
        e.emoji = "🏖️"
        #expect(NotificationPlanner.plan(for: [e], now: now).map(\.id) != renamed.map(\.id))
        // Unchanged content keeps the same id across runs (no randomized hashing).
        #expect(NotificationPlanner.contentFingerprint("Holiday|🏖️") == NotificationPlanner.contentFingerprint("Holiday|🏖️"))
        #expect(NotificationPlanner.contentFingerprint("a") == "af63dc4c8601ec8c")
    }

    @Test func skipsRemindersInThePast() {
        let e = makeEvent(target: date(2026, 3, 12, 9), reminders: [.atTime, .oneWeekBefore])
        let plan = NotificationPlanner.plan(for: [e], now: now)
        #expect(plan.map(\.fireDate) == [date(2026, 3, 12, 9)])
    }

    @Test func duplicateOffsetsCollapse() {
        let e = makeEvent(target: date(2026, 3, 20, 9), reminders: [.oneDayBefore, .custom(minutes: 1_440), .atTime, .atTime])
        #expect(NotificationPlanner.plan(for: [e], now: now).count == 2)
    }

    @Test func archivedAndPastOneOffEventsGetNothing() {
        let archived = makeEvent(target: date(2026, 3, 20), isArchived: true, reminders: [.atTime])
        let past = makeEvent(target: date(2026, 3, 1), reminders: [.atTime])
        #expect(NotificationPlanner.plan(for: [archived, past], now: now).isEmpty)
    }

    @Test func recurringEventUsesNextOccurrenceAndIDIncludesIt() {
        let e = makeEvent(target: date(2025, 3, 15, 9), recurrence: .yearly, reminders: [.atTime])
        let plan = NotificationPlanner.plan(for: [e], now: now)
        #expect(plan.first?.fireDate == date(2026, 3, 15, 9))
        #expect(plan.first?.id.contains(e.id.uuidString) == true)
    }

    @Test func respectsSystemLimit() {
        let events = (0..<100).map { i in
            makeEvent(target: date(2026, 4, 1).addingTimeInterval(Double(i) * 3_600), reminders: [.atTime, .oneDayBefore])
        }
        let plan = NotificationPlanner.plan(for: events, now: now, limit: 64)
        #expect(plan.count == 64)
        #expect(plan == plan.sorted { $0.fireDate < $1.fireDate })
    }
}

@Suite("EventTransfer JSON")
struct EventTransferTests {
    @Test func roundTripsAllFields() throws {
        let e = makeEvent(title: "Launch", target: date(2026, 5, 1, 10, tz: TZ.berlin), tz: TZ.berlin,
                          recurrence: RecurrenceRule(frequency: .monthly, interval: 2), mode: .daysSince,
                          isPinned: true, startDate: date(2026, 1, 1), reminders: [.oneDayBefore, .custom(minutes: 90)])
        let data = try EventTransfer.export([e], exportedAt: date(2026, 3, 1))
        let back = try EventTransfer.import(data)
        #expect(back == [e])
    }

    @Test func keepsMillisecondPrecision() throws {
        let t = Date(timeIntervalSince1970: 1_800_000_000.123)
        let e = makeEvent(target: t, createdAt: t, updatedAt: t)
        let back = try EventTransfer.import(EventTransfer.export([e]))
        #expect(abs(back[0].updatedAt.timeIntervalSince(t)) < 0.001)
    }

    @Test func rejectsGarbageAndUnknownVersion() {
        #expect(throws: EventTransfer.TransferError.self) { try EventTransfer.import(Data("nope".utf8)) }
        let future = Data(#"{"version":99,"exportedAt":"2026-01-01T00:00:00Z","events":[]}"#.utf8)
        #expect(throws: EventTransfer.TransferError.unsupportedVersion(99)) { try EventTransfer.import(future) }
    }

    @Test func mergeKeepsNewerCopy() {
        let id = UUID()
        var old = makeEvent(title: "Old", target: date(2026, 5, 1), updatedAt: date(2026, 1, 1)); old.id = id
        var new = makeEvent(title: "New", target: date(2026, 5, 1), updatedAt: date(2026, 2, 1)); new.id = id
        let other = makeEvent(title: "Other", target: date(2026, 6, 1))
        let merged = EventTransfer.merge(existing: [new], incoming: [old, other])
        #expect(merged.toInsertOrUpdate.map(\.title) == ["Other"])
        let merged2 = EventTransfer.merge(existing: [old], incoming: [new])
        #expect(merged2.toInsertOrUpdate.map(\.title) == ["New"])
    }

    @Test func validationRejectsBadInput() {
        var e = makeEvent(title: "   ", target: date(2026, 5, 1))
        #expect(e.validationErrors.contains(.emptyTitle))
        e.title = "Ok"
        e.timeZoneID = "Mars/Olympus"
        #expect(e.validationErrors.contains(.invalidTimeZone))
        e.timeZoneID = "UTC"
        e.startDate = date(2026, 6, 1)
        #expect(e.validationErrors.contains(.startAfterTarget))
    }
}
