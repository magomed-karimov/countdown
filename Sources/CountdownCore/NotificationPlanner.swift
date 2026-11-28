import Foundation

public struct PlannedNotification: Hashable, Sendable, Identifiable {
    /// Deterministic: event id + occurrence + offset. Re-planning yields the same id,
    /// and UNUserNotificationCenter replaces a pending request with the same id,
    /// so nothing is ever delivered twice.
    public let id: String
    public let eventID: UUID
    public let fireDate: Date
    public let title: String
    public let body: String
}

public enum NotificationPlanner {
    public static let identifierPrefix = "countdown."

    /// Stable 64-bit FNV-1a hash as 16 hex digits. `Hasher` is randomized per
    /// launch, so it can't be used for identifiers that must survive relaunches.
    public static func contentFingerprint(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(format: "%016llx", hash)
    }

    /// Plans reminders for the next occurrence of each event. macOS keeps at most
    /// 64 pending local notifications per app, so only the soonest `limit` are returned.
    public static func plan(for events: [CountdownEvent], now: Date, limit: Int = 64) -> [PlannedNotification] {
        var out: [PlannedNotification] = []
        for e in events where !e.isArchived && e.mode == .countdown && !e.reminders.isEmpty {
            let occurrence = e.occurrence(onOrAfter: now)
            guard occurrence > now else { continue }
            let offsets = Set(e.reminders.map(\.minutesBefore)).sorted()
            for minutes in offsets {
                let fire = occurrence.addingTimeInterval(-Double(minutes) * 60)
                guard fire > now else { continue }
                // The content fingerprint makes a rename or emoji change produce a new id,
                // so reconcile replaces the stale request instead of keeping the old text.
                let fingerprint = contentFingerprint("\(e.title)|\(e.emoji)")
                let id = "\(identifierPrefix)\(e.id.uuidString).\(Int(occurrence.timeIntervalSince1970)).\(minutes).\(fingerprint)"
                let body: String = minutes == 0
                    ? "Happening now"
                    : "\(ReminderOffset(minutesBefore: minutes).displayName.replacingOccurrences(of: " before", with: "")) to go"
                out.append(PlannedNotification(id: id, eventID: e.id, fireDate: fire,
                                               title: "\(e.emoji) \(e.title)".trimmingCharacters(in: .whitespaces),
                                               body: body))
            }
        }
        out.sort { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }
        return Array(out.prefix(max(0, limit)))
    }
}
