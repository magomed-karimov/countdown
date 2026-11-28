import Foundation
import SwiftData
import CountdownCore

enum AppearancePreference: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

enum MenuBarStylePreference: String, CaseIterable, Identifiable, Sendable {
    case pill, minimal
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .pill: "Colored pill (title + countdown)"
        case .minimal: "Minimal (emoji + countdown)"
        }
    }
}

enum FormatPreference: String, CaseIterable, Identifiable, Sendable {
    case compact, detailed, custom
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .compact: "Compact (5h 32m)"
        case .detailed: "Detailed (5 hours, 32 minutes)"
        case .custom: "Custom"
        }
    }
}

/// Single-row SwiftData model holding user preferences.
/// Launch-at-login is not stored here: `SMAppService` is the source of truth.
@Model
final class AppSettings {
    var showCountdownInMenuBar: Bool = true
    var showEmojiInMenuBar: Bool = true
    var showProgressInMenuBar: Bool = true
    var menuBarStyleRaw: String = MenuBarStylePreference.pill.rawValue
    /// Take turns showing each event in the menu bar.
    var rotateMenuBar: Bool = true
    var rotationSeconds: Int = 10
    var formatRaw: String = FormatPreference.compact.rawValue
    var customTemplate: String = CountdownStyle.defaultCustomTemplate
    var defaultTimeZoneID: String = TimeZone.current.identifier
    var appearanceRaw: String = AppearancePreference.system.rawValue
    var notificationsEnabled: Bool = true
    /// Minutes before; applied to new events.
    var defaultReminderMinutes: [Int] = [0]
    var calendarSyncEnabled: Bool = false
    var selectedCalendarIDs: [String] = []
    /// How far ahead to import calendar events, in days.
    var calendarLookaheadDays: Int = 90

    init() {}

    var format: FormatPreference {
        get { FormatPreference(rawValue: formatRaw) ?? .compact }
        set { formatRaw = newValue.rawValue }
    }

    var menuBarStyle: MenuBarStylePreference {
        get { MenuBarStylePreference(rawValue: menuBarStyleRaw) ?? .pill }
        set { menuBarStyleRaw = newValue.rawValue }
    }

    /// Rotation interval in seconds, or nil when rotation is off.
    var rotationInterval: Double? {
        rotateMenuBar ? MenuBarRotation.clampedInterval(Double(rotationSeconds)) : nil
    }

    var appearance: AppearancePreference {
        get { AppearancePreference(rawValue: appearanceRaw) ?? .system }
        set { appearanceRaw = newValue.rawValue }
    }

    var countdownStyle: CountdownStyle {
        switch format {
        case .compact: .compact
        case .detailed: .detailed
        case .custom: .custom(customTemplate)
        }
    }

    var defaultTimeZone: TimeZone { CountdownEvent.resolveTimeZone(defaultTimeZoneID) }
}
