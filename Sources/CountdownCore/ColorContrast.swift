import Foundation

/// WCAG 2.x contrast math on hex colors, used to keep white text readable on
/// colored event cards whatever color the user picks.
public enum ColorContrast {
    struct RGB { var r: Double; var g: Double; var b: Double }

    static func parse(_ hex: String) -> RGB? {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return RGB(r: Double((v >> 16) & 0xFF) / 255, g: Double((v >> 8) & 0xFF) / 255, b: Double(v & 0xFF) / 255)
    }

    static func hex(_ c: RGB) -> String {
        func byte(_ x: Double) -> Int { Int((min(1, max(0, x)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.r), byte(c.g), byte(c.b))
    }

    static func luminance(_ c: RGB) -> Double {
        func lin(_ x: Double) -> Double { x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    /// Contrast ratio between two hex colors (1...21). Invalid input counts as black.
    public static func ratio(_ a: String, _ b: String) -> Double {
        let la = luminance(parse(a) ?? RGB(r: 0, g: 0, b: 0))
        let lb = luminance(parse(b) ?? RGB(r: 0, g: 0, b: 0))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// The color darkened just enough (keeping its hue) for white text to reach
    /// `minimum` contrast. Colors that already pass come back unchanged.
    public static func cardBase(for hex: String, minimum: Double = 4.5) -> String {
        guard var c = parse(hex) else { return cardBase(for: "#0A84FF", minimum: minimum) }
        var out = Self.hex(c)
        var steps = 0
        while ratio(out, "#FFFFFF") < minimum, steps < 100 {
            c = RGB(r: c.r * 0.96, g: c.g * 0.96, b: c.b * 0.96)
            out = Self.hex(c)
            steps += 1
        }
        return out
    }

    /// A darker companion for the bottom of the card gradient.
    public static func cardShade(for hex: String) -> String {
        let base = parse(cardBase(for: hex)) ?? RGB(r: 0, g: 0, b: 0)
        return Self.hex(RGB(r: base.r * 0.72, g: base.g * 0.72, b: base.b * 0.72))
    }

    public struct PillColors: Equatable, Sendable {
        /// Unfilled part of the pill (very light tint of the event color).
        public let background: String
        /// Filled part: the time left (stronger tint).
        public let fill: String
        /// Title and countdown, dark enough for 4.5:1 on both parts.
        public let text: String
    }

    static func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB {
        RGB(r: a.r + (b.r - a.r) * t, g: a.g + (b.g - a.g) * t, b: a.b + (b.b - a.b) * t)
    }

    /// Colors for the menu-bar pill, derived from the event color.
    public static func pillColors(for hex: String) -> PillColors {
        let c = parse(hex) ?? parse("#0A84FF")!
        let white = RGB(r: 1, g: 1, b: 1)
        let background = Self.hex(mix(c, white, 0.86))
        let fill = Self.hex(mix(c, white, 0.55))
        // Darken the event color until it reads on the (darker) fill, and so on the background too.
        var t = c
        var text = Self.hex(t)
        var steps = 0
        while (ratio(text, fill) < 4.5 || ratio(text, background) < 4.5), steps < 120 {
            t = RGB(r: t.r * 0.94, g: t.g * 0.94, b: t.b * 0.94)
            text = Self.hex(t)
            steps += 1
        }
        return PillColors(background: background, fill: fill, text: text)
    }
}
