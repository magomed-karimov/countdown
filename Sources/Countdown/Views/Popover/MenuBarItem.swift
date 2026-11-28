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

    var body: some View {
        HStack(spacing: 5) {
            if let remaining {
                Image(nsImage: MenuBarProgressImage.make(remaining: remaining))
            }
            Text(text)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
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
