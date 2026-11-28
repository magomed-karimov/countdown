import Foundation

/// Rotates the menu-bar item through several events, swapping in place.
///
/// Stateless: the item shown is a pure function of the events and the time,
/// so every redraw agrees on it and nothing needs to be stored.
public enum MenuBarRotation {
    /// Which events take turns in the menu bar.
    /// - Pinned events, if any, rotate among themselves only.
    /// - Otherwise upcoming countdowns (including ones earlier today), soonest
    ///   first, then days-since counters.
    /// - Past one-time events are left out; if nothing else is left, the most
    ///   recent past event shows on its own.
    public static func candidates(from events: [CountdownEvent], now: Date) -> [EventOccurrence] {
        let shown = events.filter { !$0.isArchived && $0.showInMenuBar }
        let pairs = shown.map { EventOccurrence(event: $0, occurrence: $0.occurrence(onOrAfter: now)) }
        let pinned = pairs.filter(\.event.isPinned).sorted { $0.occurrence < $1.occurrence }
        if !pinned.isEmpty { return pinned }

        let countdowns = pairs
            .filter { $0.event.mode == .countdown && EventSelector.isUpcomingOrToday($0, now: now) }
            .sorted { ($0.occurrence, $0.event.title) < ($1.occurrence, $1.event.title) }
        let daysSince = pairs
            .filter { $0.event.mode == .daysSince }
            .sorted { $0.event.targetDate > $1.event.targetDate }
        let list = countdowns + daysSince
        if !list.isEmpty { return list }
        return pairs.max(by: { $0.occurrence < $1.occurrence }).map { [$0] } ?? []
    }

    public static func clampedInterval(_ seconds: Double) -> Double { min(600, max(3, seconds)) }

    /// Start of the rotation slot containing `date`.
    public static func slotStart(for date: Date, interval: Double) -> Date {
        let i = clampedInterval(interval)
        return Date(timeIntervalSinceReferenceDate: floor(date.timeIntervalSinceReferenceDate / i) * i)
    }

    public static func nextChange(after date: Date, interval: Double) -> Date {
        slotStart(for: date, interval: interval).addingTimeInterval(clampedInterval(interval))
    }

    /// The event to show now. `interval == nil` turns rotation off and returns
    /// the usual single selection (the first candidate).
    public static func current(from events: [CountdownEvent], now: Date, interval: Double?) -> EventOccurrence? {
        current(from: events, now: now, slotDate: now, interval: interval)
    }

    /// `now` decides which events are eligible (so a passed event drops out on
    /// the next minute tick even while rotation is paused); `slotDate` only
    /// decides whose turn it is.
    public static func current(from events: [CountdownEvent], now: Date, slotDate: Date, interval: Double?) -> EventOccurrence? {
        guard let interval else { return EventSelector.menuBarSelection(from: events, now: now) }
        let list = candidates(from: events, now: now)
        guard list.count > 1 else { return list.first }
        let slot = Int(floor(slotDate.timeIntervalSinceReferenceDate / clampedInterval(interval)))
        return list[((slot % list.count) + list.count) % list.count]
    }

    /// Rotation only runs when it helps: on, with something to rotate, and not
    /// while the popover is open, the screen is asleep or VoiceOver is running
    /// (a title that changes every few seconds is noise for a screen reader).
    public static func shouldRotate(enabled: Bool, candidateCount: Int, popoverOpen: Bool,
                                    screenAsleep: Bool, voiceOverOn: Bool) -> Bool {
        enabled && candidateCount > 1 && !popoverOpen && !screenAsleep && !voiceOverOn
    }
}
