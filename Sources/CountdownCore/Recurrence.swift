import Foundation

public struct RecurrenceRule: Codable, Hashable, Sendable {
    public enum Frequency: String, Codable, Sendable, CaseIterable, Identifiable {
        case none, daily, weekly, monthly, yearly
        public var id: String { rawValue }
        public var displayName: String {
            switch self {
            case .none: "Never"
            case .daily: "Daily"
            case .weekly: "Weekly"
            case .monthly: "Monthly"
            case .yearly: "Yearly"
            }
        }
        var unitName: String {
            switch self {
            case .none: ""
            case .daily: "day"
            case .weekly: "week"
            case .monthly: "month"
            case .yearly: "year"
            }
        }
    }

    public var frequency: Frequency
    /// Always >= 1. "Every 3 weeks" is `.weekly` with interval 3.
    public private(set) var interval: Int

    public init(frequency: Frequency, interval: Int = 1) {
        self.frequency = frequency
        self.interval = max(1, interval)
    }

    public mutating func setInterval(_ value: Int) { interval = max(1, value) }

    public static let none = RecurrenceRule(frequency: .none)
    public static let daily = RecurrenceRule(frequency: .daily)
    public static let weekly = RecurrenceRule(frequency: .weekly)
    public static let monthly = RecurrenceRule(frequency: .monthly)
    public static let yearly = RecurrenceRule(frequency: .yearly)

    public var isRecurring: Bool { frequency != .none }

    public var displayName: String {
        guard isRecurring else { return "Does not repeat" }
        if interval == 1 { return frequency.displayName }
        return "Every \(interval) \(frequency.unitName)s"
    }

    private enum CodingKeys: String, CodingKey { case frequency, interval }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let f = try c.decodeIfPresent(Frequency.self, forKey: .frequency) ?? .none
        let i = try c.decodeIfPresent(Int.self, forKey: .interval) ?? 1
        self.init(frequency: f, interval: i)
    }
}

/// Computes occurrences of recurring events in the event's own time zone.
///
/// Every occurrence is computed as `anchor + n * interval` from the original anchor,
/// never by stepping from the previous occurrence. That keeps month-end and leap-day
/// anchors from drifting (Jan 31 → Feb 28 → Mar 31, not Mar 28) and keeps the wall-clock
/// time fixed across DST changes.
public enum RecurrenceEngine {
    static func calendar(_ tz: TimeZone) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal
    }

    /// The `n`th occurrence (0 = anchor).
    static func occurrence(_ n: Int, anchor: Date, rule: RecurrenceRule, calendar cal: Calendar) -> Date? {
        guard n > 0 else { return anchor }
        let step = n * rule.interval
        var comps = DateComponents()
        switch rule.frequency {
        case .none: return anchor
        case .daily: comps.day = step
        case .weekly: comps.day = step * 7
        case .monthly: comps.month = step
        case .yearly: comps.year = step
        }
        // Calendar arithmetic on wall-clock components handles DST; for times that
        // don't exist on a spring-forward day, Foundation moves forward to a valid time.
        return cal.date(byAdding: comps, to: anchor, wrappingComponents: false)
    }

    /// Rough count of steps between anchor and `date`, used to jump close before scanning.
    static func estimatedSteps(from anchor: Date, to date: Date, rule: RecurrenceRule, calendar cal: Calendar) -> Int {
        guard date > anchor else { return 0 }
        let units: Int
        switch rule.frequency {
        case .none: return 0
        case .daily: units = cal.dateComponents([.day], from: anchor, to: date).day ?? 0
        case .weekly: units = (cal.dateComponents([.day], from: anchor, to: date).day ?? 0) / 7
        case .monthly: units = cal.dateComponents([.month], from: anchor, to: date).month ?? 0
        case .yearly: units = cal.dateComponents([.year], from: anchor, to: date).year ?? 0
        }
        return max(0, units / rule.interval - 1)
    }

    /// First occurrence at or after `now`. One-time events return their target
    /// unchanged, even when it is in the past.
    public static func nextOccurrence(anchor: Date, rule: RecurrenceRule, timeZone: TimeZone, onOrAfter now: Date) -> Date {
        guard rule.isRecurring, anchor < now else { return anchor }
        let cal = calendar(timeZone)
        var n = estimatedSteps(from: anchor, to: now, rule: rule, calendar: cal)
        // The estimate is at most one step short; scan forward a bounded number of steps.
        for _ in 0..<8 {
            guard let d = occurrence(n, anchor: anchor, rule: rule, calendar: cal) else { break }
            if d >= now { return d }
            n += 1
        }
        // Fallback (should never be hit): linear stepping.
        var guardCount = 0
        while guardCount < 100_000, let d = occurrence(n, anchor: anchor, rule: rule, calendar: cal) {
            if d >= now { return d }
            n += 1
            guardCount += 1
        }
        return anchor
    }

    /// Last occurrence strictly before `date`, or nil if `date` is at or before the anchor.
    public static func previousOccurrence(anchor: Date, rule: RecurrenceRule, timeZone: TimeZone, before date: Date) -> Date? {
        guard rule.isRecurring, anchor < date else { return nil }
        let cal = calendar(timeZone)
        var n = estimatedSteps(from: anchor, to: date, rule: rule, calendar: cal)
        var last: Date? = n == 0 ? anchor : occurrence(n, anchor: anchor, rule: rule, calendar: cal)
        if let l = last, l >= date { // estimate overshot; step back
            n = max(0, n - 1)
            last = occurrence(n, anchor: anchor, rule: rule, calendar: cal)
        }
        while let candidate = occurrence(n + 1, anchor: anchor, rule: rule, calendar: cal), candidate < date {
            n += 1
            last = candidate
        }
        return last
    }
}
