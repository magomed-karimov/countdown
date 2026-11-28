import Foundation
import Testing
@testable import CountdownCore

@Suite("EventQuery and duplicate")
struct EventQueryTests {
    let now = date(2026, 3, 10, 9)

    func occ(_ e: CountdownEvent) -> EventOccurrence { EventOccurrence(event: e, occurrence: e.occurrence(onOrAfter: now)) }

    @Test func searchIsCaseAndDiacriticInsensitiveAndCoversNotes() {
        var a = makeEvent(title: "Café opening", target: date(2026, 4, 1))
        var b = makeEvent(title: "Trip", target: date(2026, 5, 1))
        b.notes = "Flight to CAFE city"
        a.notes = ""
        let c = makeEvent(title: "Dentist", target: date(2026, 6, 1))
        let r = EventQuery(searchText: "cafe").apply(to: [a, b, c].map(occ))
        #expect(r.map(\.event.title) == ["Café opening", "Trip"])
    }

    @Test func filters() {
        let rec = makeEvent(title: "Rec", target: date(2026, 1, 1), recurrence: .weekly)
        let since = makeEvent(title: "Since", target: date(2025, 1, 1), mode: .daysSince)
        var cal = makeEvent(title: "Cal", target: date(2026, 4, 1)); cal.calendarItemID = "x"
        let pin = makeEvent(title: "Pin", target: date(2026, 4, 2), isPinned: true)
        let all = [rec, since, cal, pin].map(occ)
        #expect(EventQuery(filter: .recurring).apply(to: all).map(\.event.title) == ["Rec"])
        #expect(EventQuery(filter: .daysSince).apply(to: all).map(\.event.title) == ["Since"])
        #expect(EventQuery(filter: .fromCalendar).apply(to: all).map(\.event.title) == ["Cal"])
        #expect(EventQuery(filter: .pinned).apply(to: all).map(\.event.title) == ["Pin"])
        #expect(EventQuery(filter: .countdowns).apply(to: all).count == 3)
    }

    @Test func sortsWithPinnedOnTop() {
        let a = makeEvent(title: "b-late", target: date(2026, 9, 1), createdAt: date(2026, 1, 3))
        let b = makeEvent(title: "a-soon", target: date(2026, 4, 1), createdAt: date(2026, 1, 1))
        let p = makeEvent(title: "z-pinned", target: date(2027, 1, 1), isPinned: true, createdAt: date(2026, 1, 2))
        let items = [a, b, p].map(occ)
        #expect(EventQuery(sort: .soonest).apply(to: items).map(\.event.title) == ["z-pinned", "a-soon", "b-late"])
        #expect(EventQuery(sort: .latest).apply(to: items).map(\.event.title) == ["z-pinned", "b-late", "a-soon"])
        #expect(EventQuery(sort: .title).apply(to: items).map(\.event.title) == ["z-pinned", "a-soon", "b-late"])
        #expect(EventQuery(sort: .recentlyCreated).apply(to: items).map(\.event.title) == ["z-pinned", "b-late", "a-soon"])
    }

    @Test func duplicateGetsNewIdentityAndIsUnpinned() {
        var e = makeEvent(title: "Launch", target: date(2026, 5, 1), isPinned: true)
        e.calendarItemID = "ek-1"
        let d = e.duplicated(now: now)
        #expect(d.id != e.id)
        #expect(d.title == "Launch copy")
        #expect(!d.isPinned)
        #expect(d.calendarItemID == nil)
        #expect(d.createdAt == now && d.updatedAt == now)
        #expect(d.targetDate == e.targetDate && d.recurrence == e.recurrence)
    }

    @Test func oldExportWithoutNewFieldsStillDecodes() throws {
        let json = #"""
        {"version":1,"exportedAt":"2026-01-01T00:00:00Z","events":[
          {"id":"6F1C3F4B-8E7D-4C1A-9A1B-2C3D4E5F6A7B","title":"Old","targetDate":"2026-05-01T10:00:00Z"}
        ]}
        """#
        let events = try EventTransfer.import(Data(json.utf8))
        #expect(events.count == 1)
        #expect(events[0].isAllDay == false && events[0].showInMenuBar && events[0].recurrence == .none)
    }
}

@Suite("MenuBarText")
struct MenuBarTextTests {
    let now = date(2026, 3, 10, 9)

    @Test func composesEmojiAndCountdown() {
        let e = makeEvent(title: "Trip", target: now.addingTimeInterval(5 * 3_600 + 32 * 60))
        let o = EventOccurrence(event: e, occurrence: e.targetDate)
        #expect(MenuBarText.make(o, now: now, style: .compact, showEmoji: true) == "🎉 5h 32m")
        #expect(MenuBarText.make(o, now: now, style: .compact, showEmoji: false) == "5h 32m")
        #expect(MenuBarText.make(o, now: now, style: .detailed, showEmoji: false) == "5 hours, 32 minutes")
    }

    @Test func nothingSelectedOrHiddenGivesNil() {
        #expect(MenuBarText.make(nil, now: now, style: .compact, showEmoji: true) == nil)
    }

    @Test func emptyEmojiDoesNotLeaveLeadingSpace() {
        var e = makeEvent(title: "Trip", target: now.addingTimeInterval(42 * 60))
        e.emoji = "  "
        #expect(MenuBarText.make(EventOccurrence(event: e, occurrence: e.targetDate), now: now, style: .compact, showEmoji: true) == "42m")
    }

    @Test func daysSinceShowsDays() {
        let e = makeEvent(title: "Quit", target: date(2026, 1, 29, 9), mode: .daysSince)
        #expect(MenuBarText.make(EventOccurrence(event: e, occurrence: e.targetDate), now: now, style: .compact, showEmoji: false) == "40d")
    }
}

@Suite("MenuBarText progress")
struct MenuBarProgressTests {
    let now = date(2026, 3, 10, 12)

    @Test func upcomingCountdownHasRemaining() {
        let e = makeEvent(target: date(2026, 3, 11, 12), startDate: date(2026, 3, 9, 12))
        let r = MenuBarText.remaining(EventOccurrence(event: e, occurrence: e.targetDate), now: now)
        #expect(r != nil && abs(r! - 0.5) < 0.0001)
    }

    @Test func noBarForPastDaysSinceOrNothing() {
        let past = makeEvent(target: date(2026, 3, 1))
        #expect(MenuBarText.remaining(EventOccurrence(event: past, occurrence: past.targetDate), now: now) == nil)
        let since = makeEvent(target: date(2026, 1, 1), mode: .daysSince)
        #expect(MenuBarText.remaining(EventOccurrence(event: since, occurrence: since.targetDate), now: now) == nil)
        #expect(MenuBarText.remaining(nil, now: now) == nil)
    }

    @Test func fillWidthIsProportionalAndVisibleUntilTheEnd() {
        #expect(MenuBarText.fillWidth(remaining: 0.5, total: 16) == 8)
        #expect(MenuBarText.fillWidth(remaining: 0.001, total: 16) == 1.5) // never vanishes before the event
        #expect(MenuBarText.fillWidth(remaining: 0, total: 16) == 0)
        #expect(MenuBarText.fillWidth(remaining: 2, total: 16) == 16)
    }
}

@Suite("MenuBarText pill title")
struct PillTitleTests {
    @Test func shortTitlesAreKept() {
        #expect(MenuBarText.pillTitle("Anna's recital") == "Anna's recital")
    }
    @Test func longTitlesAreShortenedWithEllipsis() {
        let t = MenuBarText.pillTitle("Quarterly planning offsite in Lisbon with the team", maxLength: 20)
        #expect(t.count <= 20 && t.count >= 18)
        #expect(t.hasSuffix("…"))
    }
    @Test func whitespaceIsTrimmed() {
        #expect(MenuBarText.pillTitle("  Trip  ") == "Trip")
    }
}
