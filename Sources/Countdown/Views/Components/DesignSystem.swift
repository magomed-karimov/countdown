import SwiftUI

/// Design tokens. Native macOS look: system font and semantic system colors,
/// one spacing scale, flat surfaces (no decorative shadows or gradients).
enum DS {
    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
    }

    enum Radius {
        static let s: CGFloat = 6
        static let m: CGFloat = 10
        static let l: CGFloat = 14
    }

    enum Size {
        /// Minimum hit area for icon-only controls.
        static let iconButton: CGFloat = 28
        static let rowEmoji: CGFloat = 24
        static let heroEmoji: CGFloat = 34
        static let popoverWidth: CGFloat = 340
        /// The popover's list scrolls past this, keeping the popover short.
        static let popoverListMaxHeight: CGFloat = 240
    }

    enum Motion {
        static let hover = Animation.easeOut(duration: 0.15)
        static let change = Animation.smooth(duration: 0.25)
    }

    /// Subtle fill for grouped surfaces, adapts to light and dark mode.
    static let surface = Color.primary.opacity(0.045)
    static let hoverFill = Color.primary.opacity(0.07)
    static let pressedFill = Color.primary.opacity(0.12)
}

/// Respects "Reduce motion": no animation when it's on.
struct MotionAware<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation
    let value: V
    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

extension View {
    func motion<V: Equatable>(_ animation: Animation, value: V) -> some View {
        modifier(MotionAware(animation: animation, value: value))
    }
}

/// Icon-only button with a 28pt hit area, hover feedback, tooltip and label.
struct IconButton: View {
    let title: String
    let systemImage: String
    var role: ButtonRole?
    let action: () -> Void

    init(_ title: String, systemImage: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.role = role
        self.action = action
    }

    var body: some View {
        Button(role: role, action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
                .frame(width: DS.Size.iconButton, height: DS.Size.iconButton)
                .contentShape(Rectangle())
        }
        .buttonStyle(HoverButtonStyle(radius: DS.Radius.s))
        .foregroundStyle(.secondary)
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Flat button style: transparent until hovered or pressed.
struct HoverButtonStyle: ButtonStyle {
    var radius: CGFloat = DS.Radius.s
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(configuration.isPressed ? DS.pressedFill : hovering ? DS.hoverFill : .clear)
            )
            .onHover { hovering = $0 }
            .motion(DS.Motion.hover, value: hovering)
    }
}
