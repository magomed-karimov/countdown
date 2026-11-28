import Foundation

/// Fast ways to set an event's date: typed phrases and one-click quick picks.
/// Everything is computed in the event's own time zone.
public enum DateInput {
    public struct Result: Equatable, Sendable {
        public let date: Date
        /// True when the text named a time ("7pm", "18:30", "in 5 hours").
        public let hasTime: Bool
    }

    public struct QuickPick: Identifiable, Equatable, Sendable {
        public let title: String
        public let date: Date
        public var id: String { title }
    }

    // MARK: Parsing

    /// Parses phrases like "in 3 weeks", "tomorrow 7pm", "next friday", "dec 25".
    /// When no time is given, the time of `keepingTimeOf` (the event's current
    /// time) is kept. A month/day without a year that has already passed means
    /// next year's.
    public static func parse(_ text: String, now: Date, timeZone: TimeZone, keepingTimeOf keep: Date) -> Result? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !s.isEmpty else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone

        if let relative = parseRelative(s, now: now, calendar: cal, keep: keep) { return relative }

        // Split off a typed time ("at 7pm", "19:00", "noon"), then read the day part.
        let (dayText, time) = extractTime(s)
        let day: Date
        if dayText.isEmpty, time != nil {
            day = cal.startOfDay(for: now)   // just a time: today (or tomorrow if it has passed)
        } else if let d = parseRelativeDay(dayText, now: now, calendar: cal) {
            day = d
        } else if let d = parseAbsoluteDay(dayText, now: now, calendar: cal) {
            day = d
        } else {
            return nil
        }
        var result: Date
        if let time {
            result = at(day, hour: time.hour, minute: time.minute, calendar: cal)
            if dayText.isEmpty, result < now { result = cal.date(byAdding: .day, value: 1, to: result) ?? result }
        } else {
            result = setTime(of: day, from: keep, calendar: cal)
        }
        return Result(date: result, hasTime: time != nil)
    }

    /// today, tomorrow, (next|this) <weekday>, next week, (this|next) weekend.
    static func parseRelativeDay(_ s: String, now: Date, calendar cal: Calendar) -> Date? {
        let today = cal.startOfDay(for: now)
        let words = s.split(separator: " ").map(String.init)
        switch s {
        case "today", "tonight": return today
        case "tomorrow", "tmrw", "tmr": return cal.date(byAdding: .day, value: 1, to: today)
        case "next week":  // same as the "Next week" chip: the coming Monday
            return cal.nextDate(after: today, matching: DateComponents(weekday: 2), matchingPolicy: .nextTime)
        case "weekend", "this weekend", "next weekend":
            return cal.nextDate(after: today, matching: DateComponents(weekday: 7), matchingPolicy: .nextTime)
        default: break
        }
        let names = ["sunday": 1, "sun": 1, "monday": 2, "mon": 2, "tuesday": 3, "tue": 3, "tues": 3,
                     "wednesday": 4, "wed": 4, "thursday": 5, "thu": 5, "thurs": 5, "friday": 6, "fri": 6,
                     "saturday": 7, "sat": 7]
        let candidate = words.count == 2 && (words[0] == "next" || words[0] == "this" || words[0] == "on")
            ? words[1] : (words.count == 1 ? words[0] : "")
        if let weekday = names[candidate] {
            // Always the coming one, strictly after today.
            return cal.nextDate(after: today, matching: DateComponents(weekday: weekday), matchingPolicy: .nextTime)
        }
        return nil
    }

    /// "dec 25", "25 december", "1 feb 2025": month and day (and year if typed)
    /// via NSDataDetector; a date without a year that has passed means next year's.
    static func parseAbsoluteDay(_ s: String, now: Date, calendar cal: Calendar) -> Date? {
        guard s.range(of: #"\d"#, options: .regularExpression) != nil,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
              let match = detector.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let detected = match.date else { return nil }
        var local = Calendar(identifier: .gregorian)
        local.timeZone = match.timeZone ?? .current
        let w = local.dateComponents([.year, .month, .day], from: detected)
        let explicitYear = mentionsYear(s)
        let year = explicitYear ? w.year : cal.component(.year, from: now)
        guard var day = cal.date(from: DateComponents(year: year, month: w.month, day: w.day)) else { return nil }
        if !explicitYear, day < cal.startOfDay(for: now) {
            day = cal.date(byAdding: .year, value: 1, to: day) ?? day
        }
        return day
    }

    /// Removes a time from the text and returns it.
    static func extractTime(_ s: String) -> (String, (hour: Int, minute: Int)?) {
        let patterns: [(String, (NSTextCheckingResult, String) -> (Int, Int)?)] = [
            (#"(?:\bat\s+)?\b(\d{1,2})(?::(\d{2}))?\s*(am|pm)\b"#, { m, s in
                guard var h = Int(sub(s, m, 1)) , h >= 1, h <= 12 else { return nil }
                let min = Int(sub(s, m, 2)) ?? 0
                let pm = sub(s, m, 3) == "pm"
                if h == 12 { h = 0 }
                return (pm ? h + 12 : h, min)
            }),
            (#"(?:\bat\s+)?\b(\d{1,2}):(\d{2})\b"#, { m, s in
                guard let h = Int(sub(s, m, 1)), let min = Int(sub(s, m, 2)), h < 24, min < 60 else { return nil }
                return (h, min)
            }),
            (#"(?:\bat\s+)?\bnoon\b"#, { _, _ in (12, 0) }),
            (#"(?:\bat\s+)?\bmidnight\b"#, { _, _ in (0, 0) }),
        ]
        for (pattern, read) in patterns {
            guard let re = try? NSRegularExpression(pattern: pattern),
                  let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
                  let t = read(m, s), let r = Range(m.range, in: s) else { continue }
            var rest = s
            rest.removeSubrange(r)
            rest = rest.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
            if rest.hasSuffix(" at") { rest = String(rest.dropLast(3)) }
            return (rest.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)), (t.0, t.1))
        }
        return (s, nil)
    }

    static func sub(_ s: String, _ m: NSTextCheckingResult, _ i: Int) -> String {
        guard m.range(at: i).location != NSNotFound, let r = Range(m.range(at: i), in: s) else { return "" }
        return String(s[r])
    }

    static func parseRelative(_ s: String, now: Date, calendar cal: Calendar, keep: Date) -> Result? {
        let pattern = #"^(?:in\s+)?(a|an|one|\d{1,4})\s+(minute|min|hour|hr|day|week|wk|month|year|yr)s?(?:\s+from\s+now)?$"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let amountRange = Range(m.range(at: 1), in: s), let unitRange = Range(m.range(at: 2), in: s)
        else { return nil }
        let amountText = String(s[amountRange])
        let amount = Int(amountText) ?? 1
        let unit = String(s[unitRange])
        var comps = DateComponents()
        let timeUnit: Bool
        switch unit {
        case "minute", "min": comps.minute = amount; timeUnit = true
        case "hour", "hr": comps.hour = amount; timeUnit = true
        case "day": comps.day = amount; timeUnit = false
        case "week", "wk": comps.day = amount * 7; timeUnit = false
        case "month": comps.month = amount; timeUnit = false
        default: comps.year = amount; timeUnit = false
        }
        guard let moved = cal.date(byAdding: comps, to: now) else { return nil }
        if timeUnit { return Result(date: moved, hasTime: true) }
        return Result(date: setTime(of: moved, from: keep, calendar: cal), hasTime: false)
    }

    static func mentionsYear(_ s: String) -> Bool {
        s.range(of: #"\b(19|20)\d{2}\b"#, options: .regularExpression) != nil
    }

    static func setTime(of day: Date, from keep: Date, calendar cal: Calendar) -> Date {
        let k = cal.dateComponents([.hour, .minute], from: keep)
        return at(day, hour: k.hour ?? 9, minute: k.minute ?? 0, calendar: cal)
    }

    /// Builds the wall-clock time from components so a time that doesn't exist
    /// (a spring-forward gap) moves forward instead of failing.
    static func at(_ day: Date, hour: Int, minute: Int, calendar cal: Calendar) -> Date {
        var c = cal.dateComponents([.year, .month, .day], from: day)
        c.hour = hour
        c.minute = minute
        return cal.date(from: c) ?? day
    }

    /// Warns when a countdown is set in the past or a days-since date in the future.
    public static func pastWarning(for date: Date, mode: EventMode, now: Date) -> String? {
        switch mode {
        case .countdown where date < now: return "That’s in the past, so it will show as “ago”. Pick a later date to count down."
        case .daysSince where date > now: return "That’s in the future, so it will count down until then."
        default: return nil
        }
    }

    /// Plain-language error that says how to fix it.
    public static func errorMessage(for text: String) -> String {
        "Couldn’t read “\(text)” as a date. Try “next Friday 7pm”, “in 3 weeks” or “Dec 25”."
    }

    // MARK: Quick picks

    /// One-click dates, keeping the event's current time of day.
    public static func quickPicks(now: Date, timeZone: TimeZone, keepingTimeOf keep: Date) -> [QuickPick] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let today = cal.startOfDay(for: now)
        func at(_ day: Date?) -> Date { setTime(of: day ?? today, from: keep, calendar: cal) }
        func next(weekday: Int) -> Date? { // 1 = Sunday … 7 = Saturday; strictly after today
            cal.nextDate(after: today, matching: DateComponents(weekday: weekday), matchingPolicy: .nextTime)
        }
        return [
            QuickPick(title: "Tomorrow", date: at(cal.date(byAdding: .day, value: 1, to: today))),
            QuickPick(title: "This weekend", date: at(next(weekday: 7))),
            QuickPick(title: "Next week", date: at(next(weekday: 2))),
            QuickPick(title: "In a month", date: at(cal.date(byAdding: .month, value: 1, to: today))),
            QuickPick(title: "In 3 months", date: at(cal.date(byAdding: .month, value: 3, to: today))),
            QuickPick(title: "Next year", date: at(cal.date(byAdding: .year, value: 1, to: today))),
        ]
    }
}
