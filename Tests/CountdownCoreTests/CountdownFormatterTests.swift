import Foundation
import Testing
@testable import CountdownCore

@Suite("CountdownFormatter.compact")
struct CountdownFormatterCompactTests {
    let now = date(2026, 3, 10, 9, 0)

    func compact(_ target: Date, tz: TimeZone = TZ.utc) -> String {
        CountdownFormatter.compact(target: target, now: now, timeZone: tz)
    }

    @Test func moreThanSevenDaysShowsDaysOnly() {
        #expect(compact(now.addingTimeInterval(86 * 86_400 + 3_600)) == "86d")
        #expect(compact(now.addingTimeInterval(7 * 86_400 + 60)) == "7d")
    }

    @Test func sevenDaysOrFewerShowsDaysAndHours() {
        #expect(compact(now.addingTimeInterval(6 * 86_400 + 4 * 3_600)) == "6d 4h")
        #expect(compact(now.addingTimeInterval(7 * 86_400)) == "7d")
        #expect(compact(now.addingTimeInterval(86_400 + 30 * 60)) == "1d")
    }

    @Test func underTwentyFourHoursShowsHoursAndMinutes() {
        #expect(compact(now.addingTimeInterval(5 * 3_600 + 32 * 60)) == "5h 32m")
        #expect(compact(now.addingTimeInterval(3 * 3_600)) == "3h")
    }

    @Test func underOneHourShowsMinutes() {
        #expect(compact(now.addingTimeInterval(42 * 60)) == "42m")
    }

    @Test func partialMinutesRoundUpSoItNeverShowsZero() {
        #expect(compact(now.addingTimeInterval(41 * 60 + 1)) == "42m")
        #expect(compact(now.addingTimeInterval(20)) == "1m")
        // 23h 59m 30s rounds up to a full day.
        #expect(compact(now.addingTimeInterval(86_400 - 30)) == "1d")
    }

    @Test func eventThatStartedEarlierTodayShowsToday() {
        #expect(compact(now) == "Today")
        #expect(compact(now.addingTimeInterval(-3 * 3_600)) == "Today")
    }

    @Test func allDayEventShowsTodayForTheWholeDay() {
        let midnight = date(2026, 3, 10, 0, 0, tz: TZ.kolkata)
        let later = date(2026, 3, 10, 5, 0) // 10:30 Kolkata, same day there
        #expect(CountdownFormatter.string(target: midnight, now: later, timeZone: TZ.kolkata, style: .compact, isAllDay: true) == "Today")
        // Tomorrow's all-day event still counts down.
        let tomorrow = date(2026, 3, 11, 0, 0, tz: TZ.kolkata)
        #expect(CountdownFormatter.string(target: tomorrow, now: later, timeZone: TZ.kolkata, style: .compact, isAllDay: true) == "13h 30m")
    }

    @Test func pastEventShowsCalendarDaysAgo() {
        #expect(compact(now.addingTimeInterval(-3 * 86_400)) == "3d ago")
        // Yesterday at 23:00 is one calendar day ago, even if < 24h.
        #expect(compact(date(2026, 3, 9, 23, 0)) == "1d ago")
    }

    @Test func todayUsesTheEventTimeZone() {
        // 09:00 UTC = 14:30 in Kolkata. An event at 01:00 Kolkata is the same Kolkata day.
        let earlyKolkata = date(2026, 3, 10, 1, 0, tz: TZ.kolkata)
        #expect(compact(earlyKolkata, tz: TZ.kolkata) == "Today")
        // 02:00 New York on 10 Mar is 06:00 UTC, still 10 Mar there (05:00 NY now), so it's past "Today".
        let nyMorning = date(2026, 3, 10, 2, 0, tz: TZ.newYork)
        #expect(compact(nyMorning, tz: TZ.newYork) == "Today")
    }
}

@Suite("CountdownFormatter detailed, custom and days-since")
struct CountdownFormatterOtherTests {
    let now = date(2026, 3, 10, 9, 0)

    @Test func detailedSpellsOutUnits() {
        let s = CountdownFormatter.string(
            target: now.addingTimeInterval(2 * 86_400 + 3_600 + 5 * 60), now: now,
            timeZone: TZ.utc, style: .detailed)
        #expect(s == "2 days, 1 hour, 5 minutes")
        let one = CountdownFormatter.string(
            target: now.addingTimeInterval(60), now: now, timeZone: TZ.utc, style: .detailed)
        #expect(one == "1 minute")
    }

    @Test func customTemplateReplacesTokens() {
        let s = CountdownFormatter.string(
            target: now.addingTimeInterval(3 * 86_400 + 2 * 3_600 + 7 * 60), now: now,
            timeZone: TZ.utc, style: .custom("{d}:{h}:{m} left"))
        #expect(s == "3:2:7 left")
    }

    @Test func customTemplateFallsBackForPastEvents() {
        let s = CountdownFormatter.string(
            target: now.addingTimeInterval(-2 * 86_400), now: now,
            timeZone: TZ.utc, style: .custom("{d}d"))
        #expect(s == "2d ago")
    }

    @Test func daysSinceCountsCalendarDays() {
        let since = CountdownFormatter.daysSince(from: date(2026, 3, 1, 22, 0), now: now, timeZone: TZ.utc)
        #expect(since == "9d")
        #expect(CountdownFormatter.daysSince(from: date(2026, 3, 10, 1, 0), now: now, timeZone: TZ.utc) == "Today")
        // Future start dates count down instead.
        #expect(CountdownFormatter.daysSince(from: now.addingTimeInterval(42 * 60), now: now, timeZone: TZ.utc) == "42m")
    }

    @Test func accessibilityLabelIsSpokenEnglish() {
        let s = CountdownFormatter.accessibilityDescription(
            target: now.addingTimeInterval(5 * 3_600 + 32 * 60), now: now, timeZone: TZ.utc)
        #expect(s == "in 5 hours, 32 minutes")
        let past = CountdownFormatter.accessibilityDescription(
            target: now.addingTimeInterval(-3 * 86_400), now: now, timeZone: TZ.utc)
        #expect(past == "3 days ago")
    }
}
