import AppKit
import SwiftUI
import CountdownCore

/// What the menu bar shows: an optional mini bar that drains toward the event,
/// then the countdown text.
///
/// MenuBarExtra labels only draw Text and Image, so the bar is a tiny template
/// image: macOS tints it to match the menu bar (light, dark, tinted, highlighted).
/// The whole item gets one accessibility label, which is also its title for
/// VoiceOver, so it reads the countdown rather than the app name.
struct MenuBarItemLabel: View {
    let text: String
    let remaining: Double?
    /// While rotating, the widest text's width, so the item doesn't change size.
    var minTextWidth: CGFloat? = nil

    var body: some View {
        // Drawn as one image: MenuBarExtra ignores frames on its label, and an
        // image is the only way to keep a fixed width while events take turns.
        Image(nsImage: MenuBarMinimalImage.make(text: text, remaining: remaining, minTextWidth: minTextWidth))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
    }
}

/// Minimal style: optional mini bar, then emoji + countdown. Not a template
/// image (that would turn the emoji into a grey silhouette); colors are
/// resolved at draw time from the menu bar's own appearance instead.
enum MenuBarMinimalImage {
    static let gap: CGFloat = 5

    static func make(text: String, remaining: Double?, minTextWidth: CGFloat?) -> NSImage {
        let font = NSFont.menuBarFont(ofSize: 0)
        let natural = MenuBarItemLabel.textWidth(text)
        let textWidth = max(natural, minTextWidth ?? 0)
        let barWidth = remaining == nil ? 0 : MenuBarProgressImage.size.width + gap
        let size = NSSize(width: ceil(barWidth + textWidth), height: 22)
        let image = NSImage(size: size, flipped: false) { rect in
            // Runs when drawn, with the status item's appearance current.
            let color = NSColor.labelColor
            if let remaining {
                let y = (rect.height - MenuBarProgressImage.barHeight) / 2
                let track = NSRect(x: 0.5, y: y, width: MenuBarProgressImage.size.width - 1, height: MenuBarProgressImage.barHeight)
                let r = MenuBarProgressImage.barHeight / 2
                color.withAlphaComponent(0.3).setFill()
                NSBezierPath(roundedRect: track, xRadius: r, yRadius: r).fill()
                let w = MenuBarText.fillWidth(remaining: remaining, total: Double(track.width))
                if w > 0 {
                    color.setFill()
                    NSBezierPath(roundedRect: NSRect(x: track.minX, y: y, width: CGFloat(w), height: track.height),
                                 xRadius: r, yRadius: r).fill()
                }
            }
            let attributed = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
            let h = attributed.size().height
            // Centered in the reserved width so rotating text doesn't jump.
            attributed.draw(at: NSPoint(x: barWidth + (textWidth - natural) / 2, y: (rect.height - h) / 2))
            return true
        }
        image.isTemplate = false
        return image
    }
}

extension MenuBarItemLabel {
    /// Width of menu-bar text in the system menu-bar font.
    nonisolated static func textWidth(_ text: String) -> CGFloat {
        ceil(NSAttributedString(string: text, attributes: [.font: NSFont.menuBarFont(ofSize: 0)]).size().width)
    }
}

enum MenuBarProgressImage {
    static let size = NSSize(width: 18, height: 14)
    static let barHeight: CGFloat = 4

    /// A capsule track (faint) with a filled part for the time left.
    static func make(remaining: Double) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            let y = (rect.height - barHeight) / 2
            let track = NSRect(x: 0.5, y: y, width: rect.width - 1, height: barHeight)
            NSColor.black.withAlphaComponent(0.3).setFill()
            NSBezierPath(roundedRect: track, xRadius: barHeight / 2, yRadius: barHeight / 2).fill()
            let w = MenuBarText.fillWidth(remaining: remaining, total: Double(track.width))
            if w > 0 {
                let fill = NSRect(x: track.minX, y: y, width: CGFloat(w), height: barHeight)
                NSColor.black.setFill()
                NSBezierPath(roundedRect: fill, xRadius: barHeight / 2, yRadius: barHeight / 2).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "\(Int((min(1, max(0, remaining)) * 100).rounded())) percent left"
        return image
    }
}

/// The colored menu-bar pill: event title and countdown inside a rounded pill
/// whose fill drains toward the event, tinted with the event's own color.
struct MenuBarPillLabel: View {
    let title: String
    let countdown: String
    let remaining: Double?
    let colorHex: String
    var minWidth: CGFloat? = nil

    var body: some View {
        Image(nsImage: MenuBarPillImage.make(title: title, countdown: countdown,
                                             remaining: remaining, colorHex: colorHex, minWidth: minWidth))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title) \(countdown)")
    }
}

enum MenuBarPillImage {
    static let height: CGFloat = 18
    static let horizontalPadding: CGFloat = 9
    static let gap: CGFloat = 6

    static func attributes(_ color: NSColor) -> (title: [NSAttributedString.Key: Any], count: [NSAttributedString.Key: Any]) {
        ([.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: color],
         [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .bold), .foregroundColor: color])
    }

    /// Width the pill needs for this text.
    static func naturalWidth(title: String, countdown: String) -> CGFloat {
        let a = attributes(.black)
        let t = title.isEmpty ? 0 : NSAttributedString(string: title, attributes: a.title).size().width + gap
        return ceil(horizontalPadding * 2 + t + NSAttributedString(string: countdown, attributes: a.count).size().width)
    }

    static func make(title: String, countdown: String, remaining: Double?, colorHex: String,
                     minWidth: CGFloat? = nil) -> NSImage {
        let colors = ColorContrast.pillColors(for: colorHex)
        let textColor = NSColor(hexString: colors.text)
        let (titleAttrs, countAttrs) = attributes(textColor)
        let titleString = NSAttributedString(string: title, attributes: titleAttrs)
        let countString = NSAttributedString(string: countdown, attributes: countAttrs)
        let titleSize = title.isEmpty ? .zero : titleString.size()
        let countSize = countString.size()
        let natural = ceil(horizontalPadding * 2 + titleSize.width + (title.isEmpty ? 0 : gap) + countSize.width)
        let width = max(natural, minWidth ?? 0)
        let size = NSSize(width: width, height: height)

        let image = NSImage(size: size, flipped: false) { rect in
            let pill = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
            NSColor(hexString: colors.background).setFill()
            pill.fill()
            if let remaining {
                let w = MenuBarText.fillWidth(remaining: remaining, total: Double(rect.width), minimum: 3)
                if w > 0 {
                    NSGraphicsContext.saveGraphicsState()
                    pill.addClip()
                    NSColor(hexString: colors.fill).setFill()
                    NSRect(x: 0, y: 0, width: CGFloat(w), height: rect.height).fill()
                    NSGraphicsContext.restoreGraphicsState()
                }
            }
            // Center the text when the pill is wider than it needs (rotation keeps widths equal).
            var x = horizontalPadding + (width - natural) / 2
            if !title.isEmpty {
                titleString.draw(at: NSPoint(x: x, y: (rect.height - titleSize.height) / 2))
                x += titleSize.width + gap
            }
            countString.draw(at: NSPoint(x: x, y: (rect.height - countSize.height) / 2))
            return true
        }
        image.isTemplate = false
        return image
    }
}

extension NSColor {
    convenience init(hexString: String) {
        var s = hexString
        if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt32(s, radix: 16) ?? 0x0A84FF
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}
