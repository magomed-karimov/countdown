import Foundation
import SwiftData
import CountdownCore

/// SwiftData persistence for an event. Views and business logic work with the
/// `CountdownEvent` value type; this record only stores it.
///
/// Recurrence and mode are flattened into primitive columns so they stay easy to
/// query and migrate.
@Model
final class EventRecord {
    @Attribute(.unique) var id: UUID
    var title: String
    var emoji: String
    var targetDate: Date
    var isAllDay: Bool = false
    var timeZoneID: String
    var recurrenceFrequency: String
    var recurrenceInterval: Int
    var colorHex: String
    var notes: String
    var isPinned: Bool
    var isArchived: Bool
    var showInMenuBar: Bool = true
    var modeRaw: String
    var startDate: Date?
    var reminderMinutes: [Int] = []
    var calendarItemID: String?
    var createdAt: Date
    var updatedAt: Date

    init(_ e: CountdownEvent) {
        id = e.id
        title = e.title
        emoji = e.emoji
        targetDate = e.targetDate
        isAllDay = e.isAllDay
        timeZoneID = e.timeZoneID
        recurrenceFrequency = e.recurrence.frequency.rawValue
        recurrenceInterval = e.recurrence.interval
        colorHex = e.colorHex
        notes = e.notes
        isPinned = e.isPinned
        isArchived = e.isArchived
        showInMenuBar = e.showInMenuBar
        modeRaw = e.mode.rawValue
        startDate = e.startDate
        reminderMinutes = e.reminders.map(\.minutesBefore)
        calendarItemID = e.calendarItemID
        createdAt = e.createdAt
        updatedAt = e.updatedAt
    }

    func apply(_ e: CountdownEvent) {
        title = e.title
        emoji = e.emoji
        targetDate = e.targetDate
        isAllDay = e.isAllDay
        timeZoneID = e.timeZoneID
        recurrenceFrequency = e.recurrence.frequency.rawValue
        recurrenceInterval = e.recurrence.interval
        colorHex = e.colorHex
        notes = e.notes
        isPinned = e.isPinned
        isArchived = e.isArchived
        showInMenuBar = e.showInMenuBar
        modeRaw = e.mode.rawValue
        startDate = e.startDate
        reminderMinutes = e.reminders.map(\.minutesBefore)
        calendarItemID = e.calendarItemID
        createdAt = e.createdAt
        updatedAt = e.updatedAt
    }

    var value: CountdownEvent {
        CountdownEvent(
            id: id,
            title: title,
            emoji: emoji,
            targetDate: targetDate,
            isAllDay: isAllDay,
            timeZoneID: timeZoneID,
            recurrence: RecurrenceRule(
                frequency: RecurrenceRule.Frequency(rawValue: recurrenceFrequency) ?? .none,
                interval: recurrenceInterval),
            colorHex: colorHex,
            notes: notes,
            isPinned: isPinned,
            isArchived: isArchived,
            showInMenuBar: showInMenuBar,
            mode: EventMode(rawValue: modeRaw) ?? .countdown,
            startDate: startDate,
            reminders: reminderMinutes.map(ReminderOffset.init(minutesBefore:)),
            calendarItemID: calendarItemID,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}
