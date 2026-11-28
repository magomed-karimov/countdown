import Foundation

public enum CountdownStyle: Codable, Hashable, Sendable {
    /// "86d", "6d 4h", "5h 32m", "42m", "Today", "3d ago"
    case compact
    /// "2 days, 1 hour, 5 minutes"
    case detailed
    /// Template with tokens {d} {h} {m} (days, remaining hours, remaining minutes)
    /// and {D} {H} {M} (zero-padded to two digits).
    case custom(String)

    public static let defaultCustomTemplate = "{d}d {h}h {m}m"
}

/// Produces short, menu-bar friendly countdown strings. Pure and deterministic:
/// callers pass `now` so tests (and the minute ticker) control time.
public enum CountdownFormatter {
    struct Parts { var days: Int; var hours: Int; var minutes: Int }

    /// Future interval rounded *up* to the minute, so a countdown never shows "0m"
    /// while the event is still ahead.
    static func futureParts(_ interval: TimeInterval) -> Parts {
        let totalMinutes = Int((interval / 60).rounded(.up))
        return Parts(days: totalMinutes / 1_440, hours: (totalMinutes % 1_440) / 60, minutes: totalMinutes % 60)
    }

    /// Calendar days between two instants, in the given zone (start of day to start of day).
    public static func calendarDays(from start: Date, to end: Date, timeZone: TimeZone) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let a = cal.startOfDay(for: start)
        let b = cal.startOfDay(for: end)
        return cal.dateComponents([.day], from: a, to: b).day ?? 0
    }

    public static func compact(target: Date, now: Date, timeZone: TimeZone) -> String {
        string(target: target, now: now, timeZone: timeZone, style: .compact)
    }

    public static func string(target: Date, now: Date, timeZone: TimeZone, style: CountdownStyle, isAllDay: Bool = false) -> String {
        if isAllDay, calendarDays(from: target, to: now, timeZone: timeZone) == 0 { return "Today" }
        let interval = target.timeIntervalSince(now)
        if interval <= 0 {
            return pastString(target: target, now: now, timeZone: timeZone)
        }
        let p = futureParts(interval)
        switch style {
        case .compact: return compactFuture(p)
        case .detailed: return detailedFuture(p)
        case .custom(let template):
            let trimmed = template.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return compactFuture(p) }
            return trimmed
                .replacingOccurrences(of: "{D}", with: String(format: "%02d", p.days))
                .replacingOccurrences(of: "{H}", with: String(format: "%02d", p.hours))
                .replacingOccurrences(of: "{M}", with: String(format: "%02d", p.minutes))
                .replacingOccurrences(of: "{d}", with: "\(p.days)")
                .replacingOccurrences(of: "{h}", with: "\(p.hours)")
                .replacingOccurrences(of: "{m}", with: "\(p.minutes)")
        }
    }

    static func compactFuture(_ p: Parts) -> String {
        if p.days > 7 { return "\(p.days)d" }
        if p.days >= 1 { return p.hours == 0 ? "\(p.days)d" : "\(p.days)d \(p.hours)h" }
        if p.hours >= 1 { return p.minutes == 0 ? "\(p.hours)h" : "\(p.hours)h \(p.minutes)m" }
        return "\(max(1, p.minutes))m"
    }

    static func detailedFuture(_ p: Parts) -> String {
        var out: [String] = []
        if p.days > 0 { out.append(plural(p.days, "day")) }
        if p.hours > 0 { out.append(plural(p.hours, "hour")) }
        if p.minutes > 0 || out.isEmpty { out.append(plural(max(1, p.minutes), "minute")) }
        return out.joined(separator: ", ")
    }

    static func pastString(target: Date, now: Date, timeZone: TimeZone) -> String {
        let days = calendarDays(from: target, to: now, timeZone: timeZone)
        return days <= 0 ? "Today" : "\(days)d ago"
    }

    /// Label for "days since" events: calendar days elapsed since the anchor.
    public static func daysSince(from start: Date, now: Date, timeZone: TimeZone) -> String {
        if start > now { return compact(target: start, now: now, timeZone: timeZone) }
        let days = calendarDays(from: start, to: now, timeZone: timeZone)
        return days <= 0 ? "Today" : "\(days)d"
    }

    /// Spoken form for VoiceOver: "in 5 hours, 32 minutes", "3 days ago", "today".
    public static func accessibilityDescription(target: Date, now: Date, timeZone: TimeZone) -> String {
        let interval = target.timeIntervalSince(now)
        if interval <= 0 {
            let days = calendarDays(from: target, to: now, timeZone: timeZone)
            return days <= 0 ? "today" : "\(plural(days, "day")) ago"
        }
        let p = futureParts(interval)
        // Keep spoken output to the two most significant units.
        if p.days > 7 { return "in \(plural(p.days, "day"))" }
        if p.days >= 1 { return p.hours == 0 ? "in \(plural(p.days, "day"))" : "in \(plural(p.days, "day")), \(plural(p.hours, "hour"))" }
        if p.hours >= 1 { return p.minutes == 0 ? "in \(plural(p.hours, "hour"))" : "in \(plural(p.hours, "hour")), \(plural(p.minutes, "minute"))" }
        return "in \(plural(max(1, p.minutes), "minute"))"
    }

    static func plural(_ n: Int, _ unit: String) -> String { n == 1 ? "1 \(unit)" : "\(n) \(unit)s" }
}
