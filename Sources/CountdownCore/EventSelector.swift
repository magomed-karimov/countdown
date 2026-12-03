import Foundation

/// An event paired with the occurrence that is relevant at a given moment.
public struct EventOccurrence: Hashable, Sendable, Identifiable {
    public let event: CountdownEvent
    public let occurrence: Date
    public var id: UUID { event.id }

    public init(event: CountdownEvent, occurrence: Date) {
        self.event = event
        self.occurrence = occurrence
    }

    public func label(now: Date, style: CountdownStyle = .compact) -> String {
        switch event.mode {
        case .daysSince: CountdownFormatter.daysSince(from: event.targetDate, now: now, timeZone: event.timeZone)
        case .countdown: CountdownFormatter.string(target: occurrence, now: now, timeZone: event.timeZone, style: style, isAllDay: event.isAllDay)
        }
    }

    public func accessibilityLabel(now: Date) -> String {
        switch event.mode {
        case .daysSince:
            let d = CountdownFormatter.calendarDays(from: event.targetDate, to: now, timeZone: event.timeZone)
            return "\(event.title), \(CountdownFormatter.plural(max(0, d), "day")) since"
        case .countdown:
            return "\(event.title), \(CountdownFormatter.accessibilityDescription(target: occurrence, now: now, timeZone: event.timeZone))"
        }
    }
}

public struct EventGroups: Sendable {
    /// Upcoming (occurrence >= now) plus anything happening earlier today, soonest first.
    public var upcoming: [EventOccurrence] = []
    /// Occurring on today's calendar date, by time.
    public var today: [EventOccurrence] = []
    /// One-time events in the past and days-since events, most recent first.
    public var past: [EventOccurrence] = []
    public var archived: [EventOccurrence] = []
    public var all: [EventOccurrence] = []
}

public enum EventSelector {
    /// Which event the menu bar shows.
    ///
    /// 1. A pinned event (most recently updated pin, if several).
    /// 2. Otherwise the nearest countdown occurrence that is upcoming or earlier today.
    /// 3. Otherwise the most recent past / days-since event.
    public static func menuBarSelection(from events: [CountdownEvent], now: Date) -> EventOccurrence? {
        let candidates = events.filter { !$0.isArchived && $0.showInMenuBar }
        guard !candidates.isEmpty else { return nil }

        if let pinned = candidates.filter(\.isPinned).max(by: { $0.updatedAt < $1.updatedAt }) {
            return EventOccurrence(event: pinned, occurrence: pinned.occurrence(onOrAfter: now))
        }

        let pairs = candidates.map { EventOccurrence(event: $0, occurrence: $0.occurrence(onOrAfter: now)) }
        let active = pairs.filter { $0.event.mode == .countdown && isUpcomingOrToday($0, now: now) }
        if let nearest = active.min(by: { $0.occurrence < $1.occurrence }) { return nearest }
        return pairs.max(by: { $0.occurrence < $1.occurrence })
    }

    /// Small label above the popover's big card. "Next up" only for the soonest
    /// upcoming countdown: rotation may show a later one, which is "Coming up".
    public static func heroCaption(for item: EventOccurrence, events: [CountdownEvent], now: Date) -> String {
        if item.event.mode == .daysSince { return "Days since" }
        if item.occurrence < now {
            return CountdownFormatter.calendarDays(from: item.occurrence, to: now, timeZone: item.event.timeZone) == 0 ? "Today" : "Past"
        }
        if item.event.isPinned { return "Pinned" }
        let soonest = groups(from: events, now: now).upcoming.first
        return soonest?.id == item.id ? "Next up" : "Coming up"
    }

    static func isUpcomingOrToday(_ o: EventOccurrence, now: Date) -> Bool {
        o.occurrence >= now || CountdownFormatter.calendarDays(from: o.occurrence, to: now, timeZone: o.event.timeZone) == 0
    }

    /// Splits events for the popover and the main window's sidebar sections.
    /// `calendarTimeZone` decides what "today" means for the Today section (the user's zone).
    public static func groups(from events: [CountdownEvent], now: Date, calendarTimeZone: TimeZone = .current) -> EventGroups {
        var g = EventGroups()
        for e in events {
            let o = EventOccurrence(event: e, occurrence: e.occurrence(onOrAfter: now))
            if e.isArchived { g.archived.append(o); continue }
            g.all.append(o)
            let isToday = CountdownFormatter.calendarDays(from: o.occurrence, to: now, timeZone: calendarTimeZone) == 0
            if isToday { g.today.append(o) }
            if e.mode == .daysSince || o.occurrence < now {
                g.past.append(o)
            }
            if e.mode == .countdown, o.occurrence >= now {
                g.upcoming.append(o)
            }
        }
        g.upcoming.sort { $0.occurrence < $1.occurrence }
        g.today.sort { $0.occurrence < $1.occurrence }
        g.past.sort { $0.occurrence > $1.occurrence }
        g.archived.sort { $0.occurrence > $1.occurrence }
        g.all.sort { $0.occurrence < $1.occurrence }
        return g
    }
}

public enum ProgressCalculator {
    /// Elapsed fraction (0...1) from the event's start to the occurrence.
    /// Start is the explicit `startDate`, else the previous occurrence for recurring
    /// events, else `createdAt`.
    public static func fraction(for event: CountdownEvent, occurrence: Date, now: Date) -> Double {
        let start: Date
        if let s = event.startDate, s < occurrence {
            start = s
        } else if event.startDate != nil {
            return 0
        } else if event.recurrence.isRecurring,
                  let prev = RecurrenceEngine.previousOccurrence(anchor: event.targetDate, rule: event.recurrence, timeZone: event.timeZone, before: occurrence) {
            start = max(prev, event.createdAt)
        } else {
            start = event.createdAt
        }
        let total = occurrence.timeIntervalSince(start)
        guard total > 0 else { return now >= occurrence ? 1 : 0 }
        return min(1, max(0, now.timeIntervalSince(start) / total))
    }
}

public extension ProgressCalculator {
    /// Time left as a fraction (1 → 0), for bars that drain toward the event.
    static func remaining(for event: CountdownEvent, occurrence: Date, now: Date) -> Double {
        1 - fraction(for: event, occurrence: occurrence, now: now)
    }
}

public enum MinuteTicker {
    /// The next wall-clock minute boundary strictly after `date`.
    public static func nextBoundary(after date: Date) -> Date {
        let t = date.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (floor(t / 60) + 1) * 60)
    }
}

/// The text shown in the menu bar for the selected event, or nil to show the icon.
public enum MenuBarText {
    public static func make(_ selection: EventOccurrence?, now: Date, style: CountdownStyle, showEmoji: Bool) -> String? {
        guard let selection else { return nil }
        let label = selection.label(now: now, style: style)
        let emoji = selection.event.emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        return showEmoji && !emoji.isEmpty ? "\(emoji) \(label)" : label
    }

    /// Event title for the menu-bar pill, shortened so the menu bar stays tidy.
    public static func pillTitle(_ title: String, maxLength: Int = 22) -> String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > maxLength, maxLength > 1 else { return t }
        return String(t.prefix(maxLength - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Time left (1 → 0) for the menu-bar mini bar; nil when no bar should show.
    public static func remaining(_ selection: EventOccurrence?, now: Date) -> Double? {
        guard let s = selection, s.event.mode == .countdown, s.occurrence > now else { return nil }
        return ProgressCalculator.remaining(for: s.event, occurrence: s.occurrence, now: now)
    }

    /// Filled width of the mini bar. Keeps a sliver visible until the event so it
    /// never looks empty early.
    public static func fillWidth(remaining: Double, total: Double, minimum: Double = 1.5) -> Double {
        let r = min(1, max(0, remaining))
        guard r > 0 else { return 0 }
        return max(minimum, total * r)
    }
}
