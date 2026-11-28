import Foundation
import Testing
@testable import CountdownCore

@Suite("EventSelector")
struct EventSelectionTests {
    let now = date(2026, 3, 10, 9)

    @Test func emptyListSelectsNothing() {
        #expect(EventSelector.menuBarSelection(from: [], now: now) == nil)
    }

    @Test func nearestUpcomingWinsByDefault() {
        let far = makeEvent(title: "Far", target: date(2026, 6, 1))
        let near = makeEvent(title: "Near", target: date(2026, 3, 12))
        let past = makeEvent(title: "Past", target: date(2026, 3, 1))
        let s = EventSelector.menuBarSelection(from: [far, past, near], now: now)
        #expect(s?.event.title == "Near")
    }

    @Test func recurringNextOccurrenceIsUsedForOrdering() {
        let yearly = makeEvent(title: "Birthday", target: date(2020, 3, 11), recurrence: .yearly)
        let oneOff = makeEvent(title: "Trip", target: date(2026, 3, 20))
        let s = EventSelector.menuBarSelection(from: [oneOff, yearly], now: now)
        #expect(s?.event.title == "Birthday")
        #expect(s?.occurrence == date(2026, 3, 11))
    }

    @Test func pinnedEventOverridesNearest() {
        let near = makeEvent(title: "Near", target: date(2026, 3, 12))
        let pinned = makeEvent(title: "Pinned", target: date(2026, 9, 1), isPinned: true)
        #expect(EventSelector.menuBarSelection(from: [near, pinned], now: now)?.event.title == "Pinned")
    }

    @Test func mostRecentlyUpdatedPinWinsWhenSeveralArePinned() {
        let a = makeEvent(title: "A", target: date(2026, 9, 1), isPinned: true, updatedAt: date(2026, 2, 1))
        let b = makeEvent(title: "B", target: date(2026, 10, 1), isPinned: true, updatedAt: date(2026, 3, 1))
        #expect(EventSelector.menuBarSelection(from: [a, b], now: now)?.event.title == "B")
    }

    @Test func archivedAndHiddenEventsAreIgnored() {
        let archived = makeEvent(title: "Archived", target: date(2026, 3, 11), isPinned: true, isArchived: true)
        let hidden = makeEvent(title: "Hidden", target: date(2026, 3, 11), showInMenuBar: false)
        let shown = makeEvent(title: "Shown", target: date(2026, 4, 1))
        #expect(EventSelector.menuBarSelection(from: [archived, hidden, shown], now: now)?.event.title == "Shown")
    }

    @Test func eventEarlierTodayStillBeatsTomorrow() {
        let earlier = makeEvent(title: "Earlier", target: date(2026, 3, 10, 7))
        let tomorrow = makeEvent(title: "Tomorrow", target: date(2026, 3, 11, 7))
        #expect(EventSelector.menuBarSelection(from: [tomorrow, earlier], now: now)?.event.title == "Earlier")
    }

    @Test func whenOnlyPastEventsRemainShowMostRecent() {
        let old = makeEvent(title: "Old", target: date(2025, 1, 1))
        let recent = makeEvent(title: "Recent", target: date(2026, 3, 1))
        #expect(EventSelector.menuBarSelection(from: [old, recent], now: now)?.event.title == "Recent")
    }

    @Test func daysSinceEventIsOnlyUsedWhenNothingUpcoming() {
        let since = makeEvent(title: "Since", target: date(2025, 1, 1), mode: .daysSince)
        let upcoming = makeEvent(title: "Up", target: date(2026, 5, 1))
        #expect(EventSelector.menuBarSelection(from: [since, upcoming], now: now)?.event.title == "Up")
        #expect(EventSelector.menuBarSelection(from: [since], now: now)?.event.title == "Since")
    }

    @Test func groupsSplitIntoTodayUpcomingAndPast() {
        let today = makeEvent(title: "Today", target: date(2026, 3, 10, 20))
        let earlierToday = makeEvent(title: "EarlierToday", target: date(2026, 3, 10, 6))
        let up = makeEvent(title: "Up", target: date(2026, 4, 1))
        let past = makeEvent(title: "Past", target: date(2026, 2, 1))
        let archived = makeEvent(title: "Arch", target: date(2026, 4, 2), isArchived: true)
        let g = EventSelector.groups(from: [past, up, today, earlierToday, archived], now: now, calendarTimeZone: TZ.utc)
        #expect(g.today.map(\.event.title) == ["EarlierToday", "Today"])
        #expect(g.upcoming.map(\.event.title) == ["Today", "Up"])
        #expect(g.past.map(\.event.title) == ["EarlierToday", "Past"])
        #expect(g.archived.map(\.event.title) == ["Arch"])
    }
}

@Suite("Progress")
struct ProgressTests {
    let now = date(2026, 3, 10, 12)

    @Test func usesStartDateWhenGiven() {
        let e = makeEvent(target: date(2026, 3, 11, 12), startDate: date(2026, 3, 9, 12))
        let p = ProgressCalculator.fraction(for: e, occurrence: e.targetDate, now: now)
        #expect(abs(p - 0.5) < 0.0001)
    }

    @Test func fallsBackToCreatedAt() {
        let e = makeEvent(target: date(2026, 3, 20, 12), createdAt: date(2026, 3, 0 + 1, 12) - 86_400 * 0)
        let p = ProgressCalculator.fraction(for: e, occurrence: e.targetDate, now: now)
        #expect(abs(p - (9.0 / 19.0)) < 0.0001)
    }

    @Test func recurringUsesPreviousOccurrence() {
        let e = makeEvent(target: date(2026, 1, 1, 12), recurrence: .daily, createdAt: date(2025, 12, 1))
        let occ = date(2026, 3, 11, 12)
        let p = ProgressCalculator.fraction(for: e, occurrence: occ, now: date(2026, 3, 11, 0))
        #expect(abs(p - 0.5) < 0.0001)
    }

    @Test func clampsToZeroAndOne() {
        let e = makeEvent(target: date(2026, 3, 1), startDate: date(2026, 2, 1))
        #expect(ProgressCalculator.fraction(for: e, occurrence: e.targetDate, now: now) == 1)
        let f = makeEvent(target: date(2026, 5, 1), startDate: date(2026, 4, 1))
        #expect(ProgressCalculator.fraction(for: f, occurrence: f.targetDate, now: now) == 0)
        let invalid = makeEvent(target: date(2026, 5, 1), startDate: date(2026, 6, 1))
        #expect(ProgressCalculator.fraction(for: invalid, occurrence: invalid.targetDate, now: now) == 0)
    }
}

@Suite("MinuteTicker")
struct MinuteTickerTests {
    @Test func nextTickIsTheNextMinuteBoundary() {
        #expect(MinuteTicker.nextBoundary(after: date(2026, 3, 10, 9, 0, 0)) == date(2026, 3, 10, 9, 1, 0))
        #expect(MinuteTicker.nextBoundary(after: date(2026, 3, 10, 9, 0, 59)) == date(2026, 3, 10, 9, 1, 0))
        #expect(MinuteTicker.nextBoundary(after: date(2026, 3, 10, 9, 0, 0).addingTimeInterval(0.5)) == date(2026, 3, 10, 9, 1, 0))
    }
}

@Suite("Remaining progress")
struct RemainingProgressTests {
    let now = date(2026, 3, 10, 12)

    @Test func remainingIsTheComplementOfElapsedAndDrains() {
        let e = makeEvent(target: date(2026, 3, 11, 12), startDate: date(2026, 3, 9, 12))
        #expect(abs(ProgressCalculator.remaining(for: e, occurrence: e.targetDate, now: now) - 0.5) < 0.0001)
        let later = ProgressCalculator.remaining(for: e, occurrence: e.targetDate, now: date(2026, 3, 11, 0))
        #expect(abs(later - 0.25) < 0.0001)
    }

    @Test func remainingIsZeroAtOrAfterTheEventAndOneBeforeStart() {
        let e = makeEvent(target: date(2026, 3, 11, 12), startDate: date(2026, 3, 9, 12))
        #expect(ProgressCalculator.remaining(for: e, occurrence: e.targetDate, now: date(2026, 3, 12)) == 0)
        #expect(ProgressCalculator.remaining(for: e, occurrence: e.targetDate, now: date(2026, 3, 1)) == 1)
    }
}
