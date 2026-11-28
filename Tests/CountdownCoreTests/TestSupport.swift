import Foundation
@testable import CountdownCore

enum TZ {
    static let berlin = TimeZone(identifier: "Europe/Berlin")!
    static let newYork = TimeZone(identifier: "America/New_York")!
    static let kolkata = TimeZone(identifier: "Asia/Kolkata")!
    static let utc = TimeZone(identifier: "UTC")!
}

/// Builds a date from wall-clock components in a given time zone.
func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0, _ s: Int = 0, tz: TimeZone = TZ.utc) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    return cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
}

/// Wall-clock components of a date in a time zone.
func wall(_ date: Date, tz: TimeZone) -> DateComponents {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    return cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
}

func makeEvent(
    title: String = "Event",
    target: Date,
    tz: TimeZone = TZ.utc,
    recurrence: RecurrenceRule = .none,
    mode: EventMode = .countdown,
    isPinned: Bool = false,
    isArchived: Bool = false,
    showInMenuBar: Bool = true,
    startDate: Date? = nil,
    createdAt: Date = date(2026, 1, 1),
    updatedAt: Date? = nil,
    reminders: [ReminderOffset] = []
) -> CountdownEvent {
    CountdownEvent(
        id: UUID(),
        title: title,
        emoji: "🎉",
        targetDate: target,
        timeZoneID: tz.identifier,
        recurrence: recurrence,
        colorHex: "#0A84FF",
        notes: "",
        isPinned: isPinned,
        isArchived: isArchived,
        showInMenuBar: showInMenuBar,
        mode: mode,
        startDate: startDate,
        reminders: reminders,
        createdAt: createdAt,
        updatedAt: updatedAt ?? createdAt
    )
}
