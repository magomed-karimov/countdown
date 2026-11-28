import Foundation
import Testing
@preconcurrency import UserNotifications
@testable import Countdown
@testable import CountdownCore

@Suite("EventRecord mapping")
struct EventRecordMappingTests {
    @Test func roundTripIsLossless() {
        let e = CountdownEvent(
            title: "Launch", emoji: "🚀", targetDate: Date(timeIntervalSince1970: 1_800_000_000), isAllDay: true,
            timeZoneID: "Asia/Kolkata", recurrence: RecurrenceRule(frequency: .monthly, interval: 3),
            colorHex: "#FF453A", notes: "n", isPinned: true, isArchived: false, showInMenuBar: false,
            mode: .daysSince, startDate: Date(timeIntervalSince1970: 1_700_000_000),
            reminders: [.oneDayBefore, .custom(minutes: 90)], calendarItemID: "ek|1",
            createdAt: Date(timeIntervalSince1970: 1_600_000_000), updatedAt: Date(timeIntervalSince1970: 1_650_000_000))
        #expect(EventRecord(e).value == e)
    }

    @Test func unknownRawValuesFallBackSafely() {
        let r = EventRecord(CountdownEvent(title: "x", targetDate: .now))
        r.recurrenceFrequency = "fortnightly"
        r.modeRaw = "weird"
        r.recurrenceInterval = 0
        #expect(r.value.recurrence == .none)
        #expect(r.value.mode == .countdown)
    }
}

@MainActor
final class FakeCenter: NotificationCenterClient {
    var status: UNAuthorizationStatus = .authorized
    var grant = true
    var pending: [String] = []
    var addCalls = 0
    var removeCalls: [[String]] = []
    var requests = 0

    func authorizationStatus() async -> UNAuthorizationStatus { status }
    func requestAuthorization() async throws -> Bool {
        requests += 1
        status = grant ? .authorized : .denied
        return grant
    }
    func pendingIdentifiers() async -> [String] { pending }
    func add(_ p: PlannedNotification) async throws { addCalls += 1; pending.append(p.id) }
    func removePending(_ ids: [String]) { removeCalls.append(ids); pending.removeAll { ids.contains($0) } }
}

@Suite("NotificationScheduler reconcile")
@MainActor
struct NotificationReconcileTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func event(_ offset: TimeInterval, reminders: [ReminderOffset] = [.atTime, .oneDayBefore]) -> CountdownEvent {
        CountdownEvent(title: "E", targetDate: now.addingTimeInterval(offset), timeZoneID: "UTC", reminders: reminders)
    }

    @Test func reschedulingTwiceAddsNothingNew() async {
        let center = FakeCenter()
        let s = NotificationScheduler(client: center, now: { now })
        let events = [event(10 * 86_400)]
        await s.reconcile(events: events, enabled: true)
        await s.reconcile(events: events, enabled: true)
        #expect(center.addCalls == 2)
        #expect(Set(center.pending).count == center.pending.count)
        #expect(s.pendingCount == 2)
    }

    @Test func removesOnlyStaleRequestsAndLeavesOtherAppsAlone() async {
        let center = FakeCenter()
        center.pending = ["someone.else"]
        let s = NotificationScheduler(client: center, now: { now })
        var e = event(10 * 86_400)
        await s.reconcile(events: [e], enabled: true)
        e.reminders = [.atTime]
        await s.reconcile(events: [e], enabled: true)
        #expect(center.pending.contains("someone.else"))
        #expect(center.pending.filter { $0.hasPrefix(NotificationPlanner.identifierPrefix) }.count == 1)
    }

    @Test func renameReplacesThePendingReminder() async {
        let center = FakeCenter()
        let s = NotificationScheduler(client: center, now: { now })
        var e = event(10 * 86_400, reminders: [.atTime])
        await s.reconcile(events: [e], enabled: true)
        let old = center.pending
        e.title = "Renamed"
        await s.reconcile(events: [e], enabled: true)
        #expect(center.pending.count == 1)
        #expect(center.pending != old)
        #expect(center.removeCalls.flatMap { $0 } == old)
    }

    @Test func disabledClearsEverything() async {
        let center = FakeCenter()
        let s = NotificationScheduler(client: center, now: { now })
        await s.reconcile(events: [event(10 * 86_400)], enabled: true)
        await s.reconcile(events: [event(10 * 86_400)], enabled: false)
        #expect(center.pending.isEmpty)
    }

    @Test func deniedPermissionIsHandledQuietlyAndNotReasked() async {
        let center = FakeCenter()
        center.status = .notDetermined
        center.grant = false
        let s = NotificationScheduler(client: center, now: { now })
        await s.reconcile(events: [event(10 * 86_400)], enabled: true)
        await s.reconcile(events: [event(10 * 86_400)], enabled: true)
        #expect(center.requests == 1)
        #expect(center.addCalls == 0)
        #expect(s.permission == .denied)
    }

    @Test func noRemindersMeansNoPermissionPrompt() async {
        let center = FakeCenter()
        center.status = .notDetermined
        let s = NotificationScheduler(client: center, now: { now })
        await s.reconcile(events: [event(10 * 86_400, reminders: [])], enabled: true)
        #expect(center.requests == 0)
    }
}
