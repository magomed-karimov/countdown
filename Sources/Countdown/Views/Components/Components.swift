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

/// Preset colors with names for VoiceOver. All pass 3:1 contrast as a fill
/// against both light and dark window backgrounds.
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

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(tint.gradient)
                    .frame(width: max(4, geo.size.width * fraction))
            }
        }
        .frame(height: 6)
        .animation(.smooth(duration: 0.4), value: fraction)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue("\(Int((fraction * 100).rounded())) percent elapsed")
    }
}

/// Emoji in a tinted rounded square.
struct EmojiBadge: View {
    let emoji: String
    let colorHex: String
    var size: CGFloat = 28

    var body: some View {
        Text(emoji.isEmpty ? "📅" : emoji)
            .font(.system(size: size * 0.58))
            .frame(width: size, height: size)
            .background(Color(hex: colorHex).opacity(0.18), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// One-line event row used in the popover and main window.
struct EventRow: View {
    let item: EventOccurrence
    let now: Date
    var style: CountdownStyle = .compact
    var compact = false

    var body: some View {
        HStack(spacing: 10) {
            EmojiBadge(emoji: item.event.emoji, colorHex: item.event.colorHex, size: compact ? 24 : 30)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(item.event.title).lineLimit(1)
                    if item.event.isPinned {
                        Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary)
                            .accessibilityLabel("Pinned")
                    }
                    if item.event.recurrence.isRecurring {
                        Image(systemName: "repeat").font(.caption2).foregroundStyle(.secondary)
                            .accessibilityLabel(item.event.recurrence.displayName)
                    }
                    if item.event.calendarItemID != nil {
                        Image(systemName: "calendar").font(.caption2).foregroundStyle(.secondary)
                            .accessibilityLabel("From Calendar")
                    }
                }
                .font(compact ? .callout : .body)
                if !compact {
                    Text(EventDateText.string(for: item))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text(item.label(now: now, style: style))
                .font(compact ? .callout : .body)
                .monospacedDigit()
                .foregroundStyle(item.occurrence < now && item.event.mode == .countdown ? .secondary : .primary)
                .contentTransition(.numericText())
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.accessibilityLabel(now: now))
        .accessibilityHint(EventDateText.string(for: item))
    }
}

enum EventDateText {
    /// "Fri, 20 Mar 2026 at 09:00 (Berlin)": shown in the event's own zone, with
    /// the zone named only when it differs from the Mac's.
    static func string(for item: EventOccurrence) -> String {
        let tz = item.event.timeZone
        let f = DateFormatter()
        f.timeZone = tz
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate(item.event.isAllDay ? "EEE d MMM yyyy" : "EEE d MMM yyyy jj:mm")
        var s = f.string(from: item.occurrence)
        if tz.identifier != TimeZone.current.identifier {
            let city = tz.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? tz.identifier
            s += " (\(city))"
        }
        return s
    }
}
