import SwiftUI
import CountdownCore

/// Colors for an event card. The base is darkened as needed so white text keeps
/// at least 4.5:1 contrast for any color the user picks (ColorContrast).
struct CardPalette {
    let base: Color
    let shade: Color
    let glow: Color

    init(hex: String) {
        base = Color(hex: ColorContrast.cardBase(for: hex))
        shade = Color(hex: ColorContrast.cardShade(for: hex))
        glow = Color(hex: hex)
    }

    var gradient: LinearGradient {
        LinearGradient(colors: [base, shade], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// The signature visual: a colored card with a large rounded countdown.
struct EventCard<Accessory: View>: View {
    enum Size { case hero, tile, preview }

    let item: EventOccurrence
    let now: Date
    var style: CountdownStyle = .compact
    var size: Size = .tile
    /// Overrides the small label at the top (the popover passes "Next up" / "Coming up").
    var captionOverride: String? = nil
    @ViewBuilder var accessory: Accessory

    @Environment(\.colorScheme) private var scheme

    private var palette: CardPalette { CardPalette(hex: item.event.colorHex) }
    private var label: String { item.label(now: now, style: style) }
    private var isPast: Bool { item.event.mode == .countdown && item.occurrence < now }

    private var caption: String {
        if let captionOverride { return captionOverride }
        switch item.event.mode {
        case .daysSince: return "Days since"
        case .countdown:
            if isPast { return CountdownFormatter.calendarDays(from: item.occurrence, to: now, timeZone: item.event.timeZone) == 0 ? "Today" : "Past" }
            return size == .hero ? "Upcoming" : (item.event.recurrence.isRecurring ? item.event.recurrence.displayName : "Countdown")
        }
    }

    private var numberSize: CGFloat {
        switch size {
        case .hero: 38
        case .tile: 34
        case .preview: 30
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .center, spacing: DS.Space.s) {
                Text(caption.uppercased())
                    .font(.caption2.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(.white.opacity(0.92))
                Spacer(minLength: 0)
                HStack(spacing: 0) { accessory }
                    .foregroundStyle(.white)
                    .environment(\.colorScheme, .dark)
            }
            .frame(minHeight: size == .hero ? DS.Size.iconButton : 16)

            HStack(alignment: .center, spacing: DS.Space.s) {
                EventEmoji(emoji: item.event.emoji, size: size == .hero ? 30 : 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.event.title.isEmpty ? "Untitled" : item.event.title)
                        .font(size == .hero ? .title3.weight(.semibold) : .headline)
                        .lineLimit(size == .tile ? 1 : 2)
                    Text(EventDateText.subtitle(for: item, now: now))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                }
            }

            if size != .hero { Spacer(minLength: 0) }

            Text(label)
                .font(.system(size: numberSize, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .motion(DS.Motion.change, value: label)
                .minimumScaleFactor(0.5)
                .lineLimit(1)

            if item.event.mode == .countdown, !isPast, size != .preview {
                let remaining = ProgressCalculator.remaining(for: item.event, occurrence: item.occurrence, now: now)
                HStack(spacing: DS.Space.s) {
                    DrainBar(remaining: remaining, tint: .white, track: .white.opacity(0.28),
                             width: size == .hero ? 96 : 72, height: size == .hero ? 4 : 3)
                    Text("\(Int((remaining * 100).rounded()))% left")
                        .font(.caption2.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.92))
                        .accessibilityHidden(true)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(DS.Space.m + DS.Space.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: size == .hero ? nil : (size == .tile ? 168 : 132))
        .fixedSize(horizontal: false, vertical: size == .hero)
        .background {
            ZStack(alignment: .bottomTrailing) {
                palette.gradient
                // Soft light from the top edge for depth, kept away from the text.
                RadialGradient(colors: [.white.opacity(0.16), .clear], center: .topTrailing,
                               startRadius: 0, endRadius: size == .hero ? 220 : 160)
                // Large faint emoji as a watermark, like a sticker on the card.
                Text(item.event.emoji)
                    .font(.system(size: size == .hero ? 120 : 92))
                    .rotationEffect(.degrees(-14))
                    .opacity(0.16)
                    .offset(x: 22, y: 26)
                    .accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: size == .hero ? 18 : DS.Radius.l, style: .continuous))
        }
        .overlay(
            RoundedRectangle(cornerRadius: size == .hero ? 18 : DS.Radius.l, style: .continuous)
                .strokeBorder(.white.opacity(scheme == .dark ? 0.12 : 0.0), lineWidth: 1)
        )
        .shadow(color: palette.glow.opacity(scheme == .dark ? 0.0 : 0.28), radius: 12, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.accessibilityLabel(now: now))
        .accessibilityHint(EventDateText.string(for: item))
    }
}

extension EventCard where Accessory == EmptyView {
    init(item: EventOccurrence, now: Date, style: CountdownStyle = .compact, size: Size = .tile,
         captionOverride: String? = nil) {
        self.init(item: item, now: now, style: style, size: size, captionOverride: captionOverride) { EmptyView() }
    }
}
