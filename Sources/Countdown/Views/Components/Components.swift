import SwiftUI
import CountdownCore

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        guard s.count == 6, Scanner(string: s).scanHexInt64(&v) else {
            self = .accentColor
            return
        }
        self = Color(.sRGB,
                     red: Double((v >> 16) & 0xFF) / 255,
                     green: Double((v >> 8) & 0xFF) / 255,
                     blue: Double(v & 0xFF) / 255)
    }
}

/// Event colors with names for VoiceOver. Each reaches 3:1 as a fill against
/// both light and dark window backgrounds (non-text contrast).
enum EventPalette {
    static let colors: [(name: String, hex: String)] = [
        ("Blue", "#0A84FF"), ("Indigo", "#5E5CE6"), ("Purple", "#BF5AF2"), ("Pink", "#FF375F"),
        ("Red", "#FF453A"), ("Orange", "#FF9F0A"), ("Yellow", "#D9A400"), ("Green", "#30B94D"),
        ("Teal", "#30B0C7"), ("Graphite", "#8E8E93"),
    ]

    static func name(for hex: String) -> String {
        colors.first { $0.hex.caseInsensitiveCompare(hex) == .orderedSame }?.name ?? "Custom"
    }
}

/// Slim progress bar with an accessible value.
struct CountdownProgressBar: View {
    let fraction: Double
    let tint: Color
    var track: Color = Color.primary.opacity(0.1)
    var height: CGFloat = 4

    var body: some View {
        Capsule()
            .fill(track)
            .frame(height: height)
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    Capsule()
                        .fill(tint)
                        .frame(width: max(height, geo.size.width * fraction))
                }
            }
            .motion(DS.Motion.change, value: fraction)
            .accessibilityElement()
            .accessibilityLabel("Progress")
            .accessibilityValue("\(Int((fraction * 100).rounded())) percent elapsed")
    }
}

/// Small bar showing the time left: full when the countdown starts, draining
/// toward the event (like a fuse), rather than filling up.
struct DrainBar: View {
    let remaining: Double
    var tint: Color
    var track: Color = Color.primary.opacity(0.1)
    var width: CGFloat = 40
    var height: CGFloat = 3

    var body: some View {
        let r = min(1, max(0, remaining))
        Capsule()
            .fill(track)
            .frame(width: width, height: height)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(tint)
                    .frame(width: max(r > 0 ? height : 0, width * r), height: height)
            }
            .motion(DS.Motion.change, value: r)
            .accessibilityElement()
            .accessibilityLabel("Time left")
            .accessibilityValue("\(Int((r * 100).rounded())) percent remaining")
    }
}

/// The event's emoji, shown as content (never as a UI icon).
struct EventEmoji: View {
    let emoji: String
    var size: CGFloat = DS.Size.rowEmoji

    var body: some View {
        Text(emoji.trimmingCharacters(in: .whitespaces).isEmpty ? "📅" : emoji)
            .font(.system(size: size * 0.8))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Small text badges shown after a title (pinned, repeating, from Calendar).
struct EventBadges: View {
    let event: CountdownEvent

    var body: some View {
        HStack(spacing: DS.Space.xs) {
            if event.isPinned {
                Image(systemName: "pin.fill").accessibilityLabel("Pinned")
            }
            if event.recurrence.isRecurring {
                Image(systemName: "repeat").accessibilityLabel(event.recurrence.displayName)
            }
            if event.calendarItemID != nil {
                Image(systemName: "calendar").accessibilityLabel("From Calendar")
            }
        }
        .font(.caption2)
        .foregroundStyle(.tertiary)
    }
}

/// One event row, shared by the popover and the main window.
struct EventRow: View {
    let item: EventOccurrence
    let now: Date
    var style: CountdownStyle = .compact
    var showsDrain = true

    private var isPast: Bool { item.event.mode == .countdown && item.occurrence < now }

    var body: some View {
        HStack(spacing: DS.Space.m) {
            EventEmoji(emoji: item.event.emoji, size: 22)
                .frame(width: 32, height: 32)
                .background(Color(hex: item.event.colorHex).opacity(isPast ? 0.1 : 0.18),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: DS.Space.xxs) {
                HStack(spacing: DS.Space.xs) {
                    Text(item.event.title)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    EventBadges(event: item.event)
                }
                Text(EventDateText.subtitle(for: item))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: DS.Space.s)
            VStack(alignment: .trailing, spacing: 3) {
            Text(item.label(now: now, style: style))
                .font(.callout.weight(.semibold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(isPast ? .secondary : .primary)
                .contentTransition(.numericText())
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, DS.Space.s)
                .padding(.vertical, 3)
                .background(isPast ? Color.primary.opacity(0.06) : Color(hex: item.event.colorHex).opacity(0.14), in: Capsule())
            if showsDrain, item.event.mode == .countdown, !isPast {
                DrainBar(remaining: ProgressCalculator.remaining(for: item.event, occurrence: item.occurrence, now: now),
                         tint: Color(hex: ColorContrast.cardBase(for: item.event.colorHex)), width: 32, height: 3)
                    .padding(.trailing, DS.Space.s)
            }
            }
        }
        .padding(.vertical, DS.Space.xs)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.accessibilityLabel(now: now))
        .accessibilityHint(EventDateText.string(for: item))
    }
}

enum EventDateText {
    /// "Fri 4 Dec 2026, 15:20 (Lisbon)": in the event's own zone, naming the zone
    /// only when it differs from the Mac's.
    static func string(for item: EventOccurrence) -> String {
        let tz = item.event.timeZone
        let f = DateFormatter()
        f.timeZone = tz
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate(item.event.isAllDay ? "EEE d MMM yyyy" : "EEE d MMM yyyy jj:mm")
        var s = f.string(from: item.occurrence)
        if tz.identifier != TimeZone.current.identifier {
            s += " (\(cityName(tz)))"
        }
        return s
    }

    /// Shorter line for rows: drops the year when it's this year, says "Since …" for days-since events.
    static func subtitle(for item: EventOccurrence, now: Date = .now) -> String {
        let tz = item.event.timeZone
        let f = DateFormatter()
        f.timeZone = tz
        f.locale = .current
        let sameYear = Calendar.current.component(.year, from: item.occurrence) == Calendar.current.component(.year, from: now)
        if item.event.mode == .daysSince {
            f.setLocalizedDateFormatFromTemplate(sameYear ? "d MMM" : "d MMM yyyy")
            return "Since \(f.string(from: item.event.targetDate))"
        }
        let date = item.event.isAllDay ? (sameYear ? "EEE d MMM" : "EEE d MMM yyyy") : (sameYear ? "EEE d MMM jj:mm" : "EEE d MMM yyyy jj:mm")
        f.setLocalizedDateFormatFromTemplate(date)
        var s = f.string(from: item.occurrence)
        if tz.identifier != TimeZone.current.identifier { s += " · \(cityName(tz))" }
        return s
    }

    static func cityName(_ tz: TimeZone) -> String {
        tz.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? tz.identifier
    }
}
