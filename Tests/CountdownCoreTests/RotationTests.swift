import Foundation
import Testing
@testable import CountdownCore

@Suite("MenuBarRotation")
struct RotationTests {
    let now = date(2026, 3, 10, 9, 0, 0)

    @Test func rotatesThroughUpcomingSoonestFirst() {
        let a = makeEvent(title: "A", target: date(2026, 3, 20))
        let b = makeEvent(title: "B", target: date(2026, 3, 12))
        let c = makeEvent(title: "C", target: date(2026, 4, 1))
        let list = MenuBarRotation.candidates(from: [a, b, c], now: now)
        #expect(list.map(\.event.title) == ["B", "A", "C"])
    }

    @Test func pinnedEventsRotateAmongThemselvesOnly() {
        let a = makeEvent(title: "A", target: date(2026, 3, 20), isPinned: true)
        let b = makeEvent(title: "B", target: date(2026, 3, 12))
        let c = makeEvent(title: "C", target: date(2026, 4, 1), isPinned: true)
        #expect(MenuBarRotation.candidates(from: [a, b, c], now: now).map(\.event.title) == ["A", "C"])
    }

    @Test func daysSinceComeAfterCountdownsAndStalePastEventsAreLeftOut() {
        let up = makeEvent(title: "Up", target: date(2026, 3, 12))
        let since = makeEvent(title: "Since", target: date(2025, 1, 1), mode: .daysSince)
        let stale = makeEvent(title: "Stale", target: date(2026, 2, 1))
        let today = makeEvent(title: "Today", target: date(2026, 3, 10, 7))
        #expect(MenuBarRotation.candidates(from: [stale, since, up, today], now: now).map(\.event.title) == ["Today", "Up", "Since"])
    }

    @Test func hiddenAndArchivedAreSkipped() {
        let hidden = makeEvent(title: "Hidden", target: date(2026, 3, 12), showInMenuBar: false)
        let archived = makeEvent(title: "Arch", target: date(2026, 3, 13), isArchived: true)
        let shown = makeEvent(title: "Shown", target: date(2026, 3, 14))
        #expect(MenuBarRotation.candidates(from: [hidden, archived, shown], now: now).map(\.event.title) == ["Shown"])
    }

    @Test func onlyPastEventsFallBackToTheMostRecentOne() {
        let old = makeEvent(title: "Old", target: date(2025, 1, 1))
        let recent = makeEvent(title: "Recent", target: date(2026, 3, 1))
        #expect(MenuBarRotation.candidates(from: [old, recent], now: now).map(\.event.title) == ["Recent"])
        #expect(MenuBarRotation.candidates(from: [], now: now).isEmpty)
    }

    @Test func currentItemAdvancesEveryIntervalAndWraps() {
        let a = makeEvent(title: "A", target: date(2026, 3, 11))
        let b = makeEvent(title: "B", target: date(2026, 3, 12))
        let c = makeEvent(title: "C", target: date(2026, 3, 13))
        let events = [a, b, c]
        let t0 = MenuBarRotation.slotStart(for: now, interval: 10)
        let titles = (0..<4).map { i in
            MenuBarRotation.current(from: events, now: t0.addingTimeInterval(Double(i) * 10 + 1), interval: 10)!.event.title
        }
        // Consecutive slots show consecutive items, wrapping around.
        let start = ["A", "B", "C"].firstIndex(of: titles[0])!
        #expect(titles == (0..<4).map { ["A", "B", "C"][(start + $0) % 3] })
        // Within one slot the item does not change.
        #expect(MenuBarRotation.current(from: events, now: t0.addingTimeInterval(2), interval: 10)!.event.title
                == MenuBarRotation.current(from: events, now: t0.addingTimeInterval(9), interval: 10)!.event.title)
    }

    @Test func disabledOrSingleItemShowsTheNormalSelection() {
        let a = makeEvent(title: "A", target: date(2026, 3, 11))
        let b = makeEvent(title: "B", target: date(2026, 3, 12))
        #expect(MenuBarRotation.current(from: [a, b], now: now, interval: nil)?.event.title == "A")
        #expect(MenuBarRotation.current(from: [b], now: now, interval: 10)?.event.title == "B")
    }

    @Test func nextChangeIsTheNextSlotBoundary() {
        let t = MenuBarRotation.slotStart(for: now, interval: 10).addingTimeInterval(3.5)
        #expect(abs(MenuBarRotation.nextChange(after: t, interval: 10).timeIntervalSince(t) - 6.5) < 0.0001)
    }

    @Test func tooShortIntervalsAreClamped() {
        #expect(MenuBarRotation.clampedInterval(1) == 3)
        #expect(MenuBarRotation.clampedInterval(10) == 10)
        #expect(MenuBarRotation.clampedInterval(10_000) == 600)
    }
}

@Suite("MenuBarRotation rules")
struct RotationRuleTests {
    let now = date(2026, 3, 10, 9)

    @Test func rotationOffUsesTheNormalPinAwareSelection() {
        let a = makeEvent(title: "A", target: date(2026, 3, 20), isPinned: true, updatedAt: date(2026, 1, 1))
        let b = makeEvent(title: "B", target: date(2026, 4, 20), isPinned: true, updatedAt: date(2026, 3, 1))
        #expect(MenuBarRotation.current(from: [a, b], now: now, interval: nil)?.event.title == "B")
    }

    @Test func pauseRules() {
        #expect(MenuBarRotation.shouldRotate(enabled: true, candidateCount: 3, popoverOpen: false, screenAsleep: false, voiceOverOn: false))
        #expect(!MenuBarRotation.shouldRotate(enabled: false, candidateCount: 3, popoverOpen: false, screenAsleep: false, voiceOverOn: false))
        #expect(!MenuBarRotation.shouldRotate(enabled: true, candidateCount: 1, popoverOpen: false, screenAsleep: false, voiceOverOn: false))
        #expect(!MenuBarRotation.shouldRotate(enabled: true, candidateCount: 3, popoverOpen: true, screenAsleep: false, voiceOverOn: false))
        #expect(!MenuBarRotation.shouldRotate(enabled: true, candidateCount: 3, popoverOpen: false, screenAsleep: true, voiceOverOn: false))
        #expect(!MenuBarRotation.shouldRotate(enabled: true, candidateCount: 3, popoverOpen: false, screenAsleep: false, voiceOverOn: true))
    }

    @Test func indexStaysValidWhenTheListShrinks() {
        let events = (1...3).map { makeEvent(title: "E\($0)", target: date(2026, 3, 10 + $0)) }
        for t in stride(from: 0.0, to: 120, by: 7) {
            let n = now.addingTimeInterval(t)
            #expect(MenuBarRotation.current(from: Array(events.prefix(2)), now: n, interval: 10) != nil)
            #expect(MenuBarRotation.current(from: events, now: n, interval: 10) != nil)
        }
    }
}

@Suite("MenuBarRotation with a paused slot")
struct RotationPausedTests {
    @Test func passedEventDropsOutEvenWhenTheSlotIsFrozen() {
        let start = date(2026, 3, 10, 9)
        let a = makeEvent(title: "A", target: date(2026, 3, 10, 10))   // in 1 h
        let b = makeEvent(title: "B", target: date(2026, 3, 11, 12))
        let c = makeEvent(title: "C", target: date(2026, 3, 12, 9))
        // Slot frozen at start (paused), but it's now the next day: A has passed.
        // (Earlier the same day it still counts, shown as "Today", by design.)
        let later = date(2026, 3, 11, 9)
        for slot in stride(from: 0.0, to: 60, by: 10) {
            let shown = MenuBarRotation.current(from: [a, b, c], now: later, slotDate: start.addingTimeInterval(slot), interval: 10)
            #expect(shown?.event.title != "A")
        }
    }

    @Test func rotationOffFollowsTheClock() {
        let a = makeEvent(title: "A", target: date(2026, 3, 10, 10))
        let b = makeEvent(title: "B", target: date(2026, 3, 11, 9))
        let later = date(2026, 3, 11, 0) // A was yesterday
        #expect(MenuBarRotation.current(from: [a, b], now: later, slotDate: date(2026, 3, 10, 9), interval: nil)?.event.title == "B")
    }
}

@Suite("Hero caption")
struct HeroCaptionTests {
    let now = date(2026, 3, 10, 9)

    @Test func soonestIsNextUpLaterIsComingUp() {
        let a = makeEvent(title: "A", target: date(2026, 3, 11))
        let b = makeEvent(title: "B", target: date(2026, 4, 1))
        let all = [a, b]
        #expect(EventSelector.heroCaption(for: EventOccurrence(event: a, occurrence: a.targetDate), events: all, now: now) == "Next up")
        #expect(EventSelector.heroCaption(for: EventOccurrence(event: b, occurrence: b.targetDate), events: all, now: now) == "Coming up")
    }

    @Test func pinnedDaysSincePastAndToday() {
        let p = makeEvent(title: "P", target: date(2026, 4, 1), isPinned: true)
        #expect(EventSelector.heroCaption(for: EventOccurrence(event: p, occurrence: p.targetDate), events: [p], now: now) == "Pinned")
        let s = makeEvent(title: "S", target: date(2025, 1, 1), mode: .daysSince)
        #expect(EventSelector.heroCaption(for: EventOccurrence(event: s, occurrence: s.targetDate), events: [s], now: now) == "Days since")
        let t = makeEvent(title: "T", target: date(2026, 3, 10, 7))
        #expect(EventSelector.heroCaption(for: EventOccurrence(event: t, occurrence: t.targetDate), events: [t], now: now) == "Today")
        let old = makeEvent(title: "O", target: date(2026, 2, 1))
        #expect(EventSelector.heroCaption(for: EventOccurrence(event: old, occurrence: old.targetDate), events: [old], now: now) == "Past")
    }
}
