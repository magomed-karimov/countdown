import Foundation
import Testing
@testable import CountdownCore

@Suite("RecurrenceEngine")
struct RecurrenceTests {
    @Test func oneTimeEventReturnsItsOwnDateEvenIfPast() {
        let anchor = date(2026, 1, 1, 10)
        let next = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .none, timeZone: TZ.utc, onOrAfter: date(2026, 5, 1))
        #expect(next == anchor)
    }

    @Test func futureAnchorIsTheNextOccurrence() {
        let anchor = date(2026, 6, 1, 10)
        let next = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .daily, timeZone: TZ.utc, onOrAfter: date(2026, 5, 1))
        #expect(next == anchor)
    }

    @Test func dailyPicksTodayIfNotYetPassedElseTomorrow() {
        let anchor = date(2026, 1, 1, 18)
        let r1 = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .daily, timeZone: TZ.utc, onOrAfter: date(2026, 3, 10, 9))
        #expect(r1 == date(2026, 3, 10, 18))
        let r2 = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .daily, timeZone: TZ.utc, onOrAfter: date(2026, 3, 10, 19))
        #expect(r2 == date(2026, 3, 11, 18))
    }

    @Test func occurrenceExactlyNowCounts() {
        let anchor = date(2026, 1, 1, 18)
        let r = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .daily, timeZone: TZ.utc, onOrAfter: date(2026, 3, 10, 18))
        #expect(r == date(2026, 3, 10, 18))
    }

    @Test func weeklyKeepsTheWeekday() {
        let anchor = date(2026, 1, 5, 9) // Monday
        let r = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .weekly, timeZone: TZ.utc, onOrAfter: date(2026, 3, 11)) // Wed
        #expect(r == date(2026, 3, 16, 9)) // next Monday
    }

    @Test func monthlyClampsToMonthEndWithoutDrifting() {
        let anchor = date(2026, 1, 31, 12)
        let feb = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .monthly, timeZone: TZ.utc, onOrAfter: date(2026, 2, 1))
        #expect(feb == date(2026, 2, 28, 12))
        // March must go back to the 31st, not stay on the 28th.
        let mar = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .monthly, timeZone: TZ.utc, onOrAfter: date(2026, 3, 1))
        #expect(mar == date(2026, 3, 31, 12))
        let apr = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .monthly, timeZone: TZ.utc, onOrAfter: date(2026, 4, 1))
        #expect(apr == date(2026, 4, 30, 12))
    }

    @Test func yearlyLeapDayFallsBackToFeb28AndReturnsOnLeapYears() {
        let anchor = date(2024, 2, 29, 8)
        let y2026 = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .yearly, timeZone: TZ.utc, onOrAfter: date(2026, 1, 1))
        #expect(y2026 == date(2026, 2, 28, 8))
        let y2028 = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .yearly, timeZone: TZ.utc, onOrAfter: date(2027, 3, 1))
        #expect(y2028 == date(2028, 2, 29, 8))
    }

    @Test func customIntervals() {
        let anchor = date(2026, 1, 1, 9)
        let every3Days = RecurrenceRule(frequency: .daily, interval: 3)
        #expect(RecurrenceEngine.nextOccurrence(anchor: anchor, rule: every3Days, timeZone: TZ.utc, onOrAfter: date(2026, 1, 2)) == date(2026, 1, 4, 9))
        let every2Weeks = RecurrenceRule(frequency: .weekly, interval: 2)
        #expect(RecurrenceEngine.nextOccurrence(anchor: anchor, rule: every2Weeks, timeZone: TZ.utc, onOrAfter: date(2026, 1, 9)) == date(2026, 1, 15, 9))
        let quarterly = RecurrenceRule(frequency: .monthly, interval: 3)
        #expect(RecurrenceEngine.nextOccurrence(anchor: anchor, rule: quarterly, timeZone: TZ.utc, onOrAfter: date(2026, 2, 1)) == date(2026, 4, 1, 9))
        let every4Years = RecurrenceRule(frequency: .yearly, interval: 4)
        #expect(RecurrenceEngine.nextOccurrence(anchor: anchor, rule: every4Years, timeZone: TZ.utc, onOrAfter: date(2027, 1, 1)) == date(2030, 1, 1, 9))
    }

    @Test func invalidIntervalIsTreatedAsOne() {
        let rule = RecurrenceRule(frequency: .daily, interval: 0)
        #expect(rule.interval == 1)
        let decoded = try! JSONDecoder().decode(RecurrenceRule.self, from: Data(#"{"frequency":"weekly","interval":-4}"#.utf8))
        #expect(decoded.interval == 1)
    }

    @Test func farFutureNowIsFast() {
        let anchor = date(1900, 1, 1, 9)
        let r = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .daily, timeZone: TZ.utc, onOrAfter: date(2026, 3, 10, 10))
        #expect(r == date(2026, 3, 11, 9))
    }

    @Test func previousOccurrenceIsTheOneBeforeNext() {
        let anchor = date(2026, 1, 15, 9)
        let prev = RecurrenceEngine.previousOccurrence(anchor: anchor, rule: .monthly, timeZone: TZ.utc, before: date(2026, 3, 20))
        #expect(prev == date(2026, 3, 15, 9))
        #expect(RecurrenceEngine.previousOccurrence(anchor: anchor, rule: .monthly, timeZone: TZ.utc, before: date(2026, 1, 1)) == nil)
    }
}

@Suite("Time zones and DST")
struct TimeZoneTests {
    @Test func dailyKeepsWallClockAcrossSpringForward() {
        // Berlin switches to CEST on 29 Mar 2026.
        let anchor = date(2026, 3, 27, 9, 0, tz: TZ.berlin)
        let next = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .daily, timeZone: TZ.berlin, onOrAfter: date(2026, 3, 29, 12, 0, tz: TZ.berlin))
        let c = wall(next, tz: TZ.berlin)
        #expect(c.day == 30 && c.hour == 9 && c.minute == 0)
        // Only 23 real hours between 28th 09:00 and 29th 09:00.
        let sat = date(2026, 3, 28, 9, 0, tz: TZ.berlin)
        let sun = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .daily, timeZone: TZ.berlin, onOrAfter: sat.addingTimeInterval(1))
        #expect(sun.timeIntervalSince(sat) == 23 * 3_600)
    }

    @Test func dailyKeepsWallClockAcrossFallBack() {
        // New York ends DST on 1 Nov 2026.
        let anchor = date(2026, 10, 30, 8, 0, tz: TZ.newYork)
        let next = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .daily, timeZone: TZ.newYork, onOrAfter: date(2026, 11, 1, 0, 0, tz: TZ.newYork))
        let c = wall(next, tz: TZ.newYork)
        #expect(c.day == 1 && c.hour == 8)
    }

    @Test func nonexistentLocalTimeMovesForward() {
        // 02:30 does not exist in Berlin on 29 Mar 2026; the occurrence must still be produced on that day.
        let anchor = date(2026, 3, 28, 2, 30, tz: TZ.berlin)
        let next = RecurrenceEngine.nextOccurrence(anchor: anchor, rule: .daily, timeZone: TZ.berlin, onOrAfter: anchor.addingTimeInterval(60))
        let c = wall(next, tz: TZ.berlin)
        #expect(c.day == 29)
        #expect(next > anchor)
    }

    @Test func sameInstantDiffersByZoneForRecurrence() {
        // A yearly 09:00 birthday in Kolkata is a different instant than 09:00 in New York.
        let k = date(2026, 5, 1, 9, 0, tz: TZ.kolkata)
        let n = date(2026, 5, 1, 9, 0, tz: TZ.newYork)
        let nextK = RecurrenceEngine.nextOccurrence(anchor: k, rule: .yearly, timeZone: TZ.kolkata, onOrAfter: date(2026, 6, 1))
        let nextN = RecurrenceEngine.nextOccurrence(anchor: n, rule: .yearly, timeZone: TZ.newYork, onOrAfter: date(2026, 6, 1))
        #expect(wall(nextK, tz: TZ.kolkata).hour == 9)
        #expect(wall(nextN, tz: TZ.newYork).hour == 9)
        #expect(nextN.timeIntervalSince(nextK) == 9.5 * 3_600)
    }

    @Test func unknownTimeZoneIdentifierFallsBackToCurrent() {
        #expect(CountdownEvent.resolveTimeZone("Not/AZone") == TimeZone.current)
        #expect(CountdownEvent.resolveTimeZone("Asia/Kolkata") == TZ.kolkata)
    }
}
