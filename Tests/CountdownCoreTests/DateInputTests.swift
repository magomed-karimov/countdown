import Foundation
import Testing
@testable import CountdownCore

@Suite("DateInput parsing")
struct DateInputParsingTests {
    // Tuesday 10 March 2026, 09:00 UTC
    let now = date(2026, 3, 10, 9, 0)
    let tz = TZ.utc
    let keep = date(2026, 3, 10, 18, 30) // the event's current time of day: 18:30

    func parse(_ s: String) -> DateInput.Result? {
        DateInput.parse(s, now: now, timeZone: tz, keepingTimeOf: keep)
    }

    @Test func relativeAmounts() {
        #expect(parse("in 3 weeks")?.date == date(2026, 3, 31, 18, 30))
        #expect(parse("in 2 days")?.date == date(2026, 3, 12, 18, 30))
        #expect(parse("in 1 month")?.date == date(2026, 4, 10, 18, 30))
        #expect(parse("in a year")?.date == date(2027, 3, 10, 18, 30))
        #expect(parse("3 weeks")?.date == date(2026, 3, 31, 18, 30))
        #expect(parse("in 5 hours")?.date == date(2026, 3, 10, 14, 0))
        #expect(parse("in 5 hours")?.hasTime == true)
    }

    @Test func todayAndTomorrowKeepTheEventsTime() {
        #expect(parse("tomorrow")?.date == date(2026, 3, 11, 18, 30))
        #expect(parse("Tomorrow")?.hasTime == false)
    }

    @Test func explicitTimeIsUsed() {
        let r = parse("tomorrow 7pm")
        #expect(r?.date == date(2026, 3, 11, 19, 0))
        #expect(r?.hasTime == true)
    }

    @Test func weekdayMeansTheNextOne() {
        let r = parse("next friday 7pm")
        #expect(wall(r!.date, tz: tz).day == 13 || wall(r!.date, tz: tz).day == 20)
        #expect(wall(r!.date, tz: tz).hour == 19)
    }

    @Test func monthDayWithoutYearRollsIntoTheFuture() {
        #expect(parse("dec 25")?.date == date(2026, 12, 25, 18, 30))
        // 1 Feb has passed this year, so it means next year.
        #expect(parse("feb 1")?.date == date(2027, 2, 1, 18, 30))
    }

    @Test func explicitYearIsRespectedEvenIfPast() {
        #expect(wall(parse("1 feb 2025")!.date, tz: tz).year == 2025)
    }

    @Test func gibberishReturnsNil() {
        #expect(parse("") == nil)
        #expect(parse("banana") == nil)
    }

    @Test func respectsTheEventTimeZone() {
        let k = TZ.kolkata
        let r = DateInput.parse("tomorrow 9am", now: now, timeZone: k, keepingTimeOf: keep)!
        #expect(wall(r.date, tz: k).hour == 9)
        #expect(wall(r.date, tz: k).day == 11)
    }

    @Test func friendlyErrorMessage() {
        #expect(DateInput.errorMessage(for: "banana").contains("banana"))
        #expect(DateInput.errorMessage(for: "banana").contains("next Friday 7pm"))
    }
}

@Suite("DateInput quick picks")
struct QuickPickTests {
    let now = date(2026, 3, 10, 9, 0) // Tuesday
    let keep = date(2026, 3, 10, 18, 30)

    func pick(_ title: String) -> Date? {
        DateInput.quickPicks(now: now, timeZone: TZ.utc, keepingTimeOf: keep).first { $0.title == title }?.date
    }

    @Test func picksLandOnSensibleDays() {
        #expect(pick("Tomorrow") == date(2026, 3, 11, 18, 30))
        #expect(pick("This weekend") == date(2026, 3, 14, 18, 30))   // Saturday
        #expect(pick("Next week") == date(2026, 3, 16, 18, 30))      // Monday
        #expect(pick("In a month") == date(2026, 4, 10, 18, 30))
        #expect(pick("In 3 months") == date(2026, 6, 10, 18, 30))
        #expect(pick("Next year") == date(2027, 3, 10, 18, 30))
    }

    @Test func weekendOnSaturdayMeansNextSaturday() {
        let sat = date(2026, 3, 14, 9, 0)
        let p = DateInput.quickPicks(now: sat, timeZone: TZ.utc, keepingTimeOf: keep).first { $0.title == "This weekend" }!
        #expect(p.date == date(2026, 3, 21, 18, 30))
        #expect(p.title == "This weekend")
    }
}

@Suite("DateInput edge cases")
struct DateInputEdgeTests {
    let keep = date(2026, 3, 10, 18, 30)

    @Test func dstGapMovesForward() {
        let now = date(2026, 3, 1, 9, 0, tz: TZ.berlin)
        let r = DateInput.parse("mar 29 2:30am", now: now, timeZone: TZ.berlin, keepingTimeOf: keep)!
        let w = wall(r.date, tz: TZ.berlin)
        #expect(w.day == 29 && w.hour == 3 && w.minute == 30)
    }

    @Test func monthDayJustPassedMeansNextYear() {
        let now = date(2026, 12, 28, 10, 0)
        #expect(wall(DateInput.parse("dec 25", now: now, timeZone: TZ.utc, keepingTimeOf: keep)!.date, tz: TZ.utc).year == 2027)
    }

    @Test func explicitPastYearIsKeptAndFlagged() {
        let now = date(2026, 12, 28, 10, 0)
        let r = DateInput.parse("dec 25 2025", now: now, timeZone: TZ.utc, keepingTimeOf: keep)!
        #expect(wall(r.date, tz: TZ.utc).year == 2025)
        #expect(DateInput.pastWarning(for: r.date, mode: .countdown, now: now) != nil)
        #expect(DateInput.pastWarning(for: r.date, mode: .daysSince, now: now) == nil)
        #expect(DateInput.pastWarning(for: date(2027, 1, 1), mode: .daysSince, now: now) != nil)
    }

    @Test func timeOnlyMeansNextOccurrenceOfThatTime() {
        let now = date(2026, 3, 10, 20, 0)
        #expect(DateInput.parse("7pm", now: now, timeZone: TZ.utc, keepingTimeOf: keep)!.date == date(2026, 3, 11, 19, 0))
        #expect(DateInput.parse("9:15pm", now: now, timeZone: TZ.utc, keepingTimeOf: keep)!.date == date(2026, 3, 10, 21, 15))
    }

    @Test func monthEndAndLeapDayQuickPicksClamp() {
        let jan31 = date(2026, 1, 31, 9, 0)
        let picks = DateInput.quickPicks(now: jan31, timeZone: TZ.utc, keepingTimeOf: keep)
        #expect(picks.first { $0.title == "In a month" }?.date == date(2026, 2, 28, 18, 30))
        let feb29 = date(2028, 2, 29, 9, 0)
        let next = DateInput.quickPicks(now: feb29, timeZone: TZ.utc, keepingTimeOf: keep).first { $0.title == "Next year" }
        #expect(next?.date == date(2029, 2, 28, 18, 30))
    }
}

@Suite("DateInput consistency")
struct DateInputConsistencyTests {
    @Test func typedNextWeekMatchesTheChip() {
        let now = date(2026, 3, 10, 9, 0)
        let keep = date(2026, 3, 10, 18, 30)
        let typed = DateInput.parse("next week", now: now, timeZone: TZ.utc, keepingTimeOf: keep)?.date
        let chip = DateInput.quickPicks(now: now, timeZone: TZ.utc, keepingTimeOf: keep).first { $0.title == "Next week" }?.date
        #expect(typed != nil && typed == chip)
    }
}
