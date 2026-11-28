import Foundation

/// Whether an event counts down to its target or counts up from it.
public enum EventMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case countdown
    case daysSince

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .countdown: "Count down"
        case .daysSince: "Days since"
        }
    }
}

/// A reminder relative to an occurrence. Stored as minutes before the occurrence.
public enum ReminderOffset: Codable, Hashable, Sendable, Identifiable {
    case atTime
    case oneDayBefore
    case oneWeekBefore
    case custom(minutes: Int)

    public var id: Int { minutesBefore }

    public var minutesBefore: Int {
        switch self {
        case .atTime: 0
        case .oneDayBefore: 1_440
        case .oneWeekBefore: 10_080
        case .custom(let m): max(0, m)
        }
    }

    public init(minutesBefore: Int) {
        switch minutesBefore {
        case ...0: self = .atTime
        case 1_440: self = .oneDayBefore
        case 10_080: self = .oneWeekBefore
        default: self = .custom(minutes: minutesBefore)
        }
    }

    public var displayName: String {
        switch self {
        case .atTime: return "At time of event"
        case .oneDayBefore: return "1 day before"
        case .oneWeekBefore: return "1 week before"
        case .custom(let m):
            if m % 1_440 == 0 { return "\(m / 1_440) days before" }
            if m % 60 == 0 { return "\(m / 60) hours before" }
            return "\(m) minutes before"
        }
    }

    // Encode as a plain integer so the JSON export stays simple and stable.
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        self.init(minutesBefore: try c.decode(Int.self))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(minutesBefore)
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.minutesBefore == rhs.minutesBefore }
    public func hash(into hasher: inout Hasher) { hasher.combine(minutesBefore) }
}

/// Plain value snapshot of an event. The SwiftData model maps to and from this,
/// so every piece of business logic is testable without a model container.
public struct CountdownEvent: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var emoji: String
    public var targetDate: Date
    /// All-day events show "Today" for their whole day instead of an hour countdown.
    public var isAllDay: Bool
    public var timeZoneID: String
    public var recurrence: RecurrenceRule
    public var colorHex: String
    public var notes: String
    public var isPinned: Bool
    public var isArchived: Bool
    public var showInMenuBar: Bool
    public var mode: EventMode
    /// Optional explicit start for the progress bar; falls back to `createdAt`.
    public var startDate: Date?
    public var reminders: [ReminderOffset]
    /// EventKit identifier when imported from Apple Calendar.
    public var calendarItemID: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        emoji: String = "📅",
        targetDate: Date,
        isAllDay: Bool = false,
        timeZoneID: String = TimeZone.current.identifier,
        recurrence: RecurrenceRule = .none,
        colorHex: String = "#0A84FF",
        notes: String = "",
        isPinned: Bool = false,
        isArchived: Bool = false,
        showInMenuBar: Bool = true,
        mode: EventMode = .countdown,
        startDate: Date? = nil,
        reminders: [ReminderOffset] = [],
        calendarItemID: String? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.emoji = emoji
        self.targetDate = targetDate
        self.isAllDay = isAllDay
        self.timeZoneID = timeZoneID
        self.recurrence = recurrence
        self.colorHex = colorHex
        self.notes = notes
        self.isPinned = isPinned
        self.isArchived = isArchived
        self.showInMenuBar = showInMenuBar
        self.mode = mode
        self.startDate = startDate
        self.reminders = reminders
        self.calendarItemID = calendarItemID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, emoji, targetDate, isAllDay, timeZoneID, recurrence, colorHex, notes, isPinned, isArchived
        case showInMenuBar, mode, startDate, reminders, calendarItemID, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji) ?? "📅"
        targetDate = try c.decode(Date.self, forKey: .targetDate)
        isAllDay = try c.decodeIfPresent(Bool.self, forKey: .isAllDay) ?? false
        timeZoneID = try c.decodeIfPresent(String.self, forKey: .timeZoneID) ?? TimeZone.current.identifier
        recurrence = try c.decodeIfPresent(RecurrenceRule.self, forKey: .recurrence) ?? .none
        colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex) ?? "#0A84FF"
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        isArchived = try c.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
        showInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showInMenuBar) ?? true
        mode = try c.decodeIfPresent(EventMode.self, forKey: .mode) ?? .countdown
        startDate = try c.decodeIfPresent(Date.self, forKey: .startDate)
        reminders = try c.decodeIfPresent([ReminderOffset].self, forKey: .reminders) ?? []
        calendarItemID = try c.decodeIfPresent(String.self, forKey: .calendarItemID)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? targetDate
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }

    public var timeZone: TimeZone { Self.resolveTimeZone(timeZoneID) }

    /// Invalid or removed identifiers fall back to the current zone instead of crashing.
    public static func resolveTimeZone(_ identifier: String) -> TimeZone {
        TimeZone(identifier: identifier) ?? .current
    }

    /// The occurrence that matters right now: the next one for recurring events,
    /// the target itself for one-time events (which may be in the past).
    public func occurrence(onOrAfter now: Date) -> Date {
        RecurrenceEngine.nextOccurrence(anchor: targetDate, rule: recurrence, timeZone: timeZone, onOrAfter: now)
    }

    public enum ValidationError: Error, Hashable, Sendable {
        case emptyTitle
        case invalidTimeZone
        case startAfterTarget
        case invalidDate
    }

    public var validationErrors: Set<ValidationError> {
        var errors = Set<ValidationError>()
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { errors.insert(.emptyTitle) }
        if TimeZone(identifier: timeZoneID) == nil { errors.insert(.invalidTimeZone) }
        if !targetDate.timeIntervalSinceReferenceDate.isFinite { errors.insert(.invalidDate) }
        if let startDate, startDate > targetDate, recurrence.frequency == .none { errors.insert(.startAfterTarget) }
        return errors
    }

    public var isValid: Bool { validationErrors.isEmpty }
}
