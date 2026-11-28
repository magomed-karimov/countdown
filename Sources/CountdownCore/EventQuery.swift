import Foundation

/// Search, filter and sort for the main window's event list.
public struct EventQuery: Hashable, Sendable {
    public enum Sort: String, CaseIterable, Identifiable, Sendable {
        case soonest, latest, title, recentlyCreated
        public var id: String { rawValue }
        public var displayName: String {
            switch self {
            case .soonest: "Soonest first"
            case .latest: "Latest first"
            case .title: "Title"
            case .recentlyCreated: "Recently added"
            }
        }
    }

    public enum Filter: String, CaseIterable, Identifiable, Sendable {
        case all, countdowns, daysSince, recurring, pinned, fromCalendar
        public var id: String { rawValue }
        public var displayName: String {
            switch self {
            case .all: "All types"
            case .countdowns: "Countdowns"
            case .daysSince: "Days since"
            case .recurring: "Recurring"
            case .pinned: "Pinned"
            case .fromCalendar: "From Calendar"
            }
        }
    }

    public var searchText: String
    public var filter: Filter
    public var sort: Sort

    public init(searchText: String = "", filter: Filter = .all, sort: Sort = .soonest) {
        self.searchText = searchText
        self.filter = filter
        self.sort = sort
    }

    public func apply(to items: [EventOccurrence]) -> [EventOccurrence] {
        let needle = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = items.filter { o in
            let e = o.event
            if !needle.isEmpty {
                let hay = "\(e.title) \(e.notes) \(e.emoji)"
                guard hay.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil else { return false }
            }
            switch filter {
            case .all: return true
            case .countdowns: return e.mode == .countdown
            case .daysSince: return e.mode == .daysSince
            case .recurring: return e.recurrence.isRecurring
            case .pinned: return e.isPinned
            case .fromCalendar: return e.calendarItemID != nil
            }
        }
        return filtered.sorted { a, b in
            // Pinned events always float to the top.
            if a.event.isPinned != b.event.isPinned { return a.event.isPinned }
            switch sort {
            case .soonest: return (a.occurrence, a.event.title) < (b.occurrence, b.event.title)
            case .latest: return (a.occurrence, a.event.title) > (b.occurrence, b.event.title)
            case .title: return a.event.title.localizedStandardCompare(b.event.title) == .orderedAscending
            case .recentlyCreated: return a.event.createdAt > b.event.createdAt
            }
        }
    }
}

public extension CountdownEvent {
    /// A copy with a fresh identity, unpinned and detached from Calendar.
    func duplicated(now: Date = .now) -> CountdownEvent {
        var copy = self
        copy.id = UUID()
        copy.title = "\(title) copy"
        copy.isPinned = false
        copy.calendarItemID = nil
        copy.createdAt = now
        copy.updatedAt = now
        return copy
    }
}
