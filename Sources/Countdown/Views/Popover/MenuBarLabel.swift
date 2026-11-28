import SwiftUI
import CountdownCore

/// The text beside the system clock. Reads only `clock.now` and the store's
/// events, so it re-renders once a minute or when an event changes.
struct MenuBarLabel: View {
    @Environment(CountdownStore.self) private var store
    @Environment(MinuteClock.self) private var clock

    var body: some View { content }

    @ViewBuilder
    private var content: some View {
        let now = clock.now
        let settings = store.settings
        if settings.showCountdownInMenuBar, let selection = store.menuBarSelection(now: now) {
            let text = selection.label(now: now, style: settings.countdownStyle)
            let prefix = settings.showEmojiInMenuBar ? "\(selection.event.emoji) " : ""
            // A plain Text keeps the menu bar's native font, vibrancy and tint in light and dark mode.
            Text(prefix + text)
                .monospacedDigit()
                .accessibilityLabel(selection.accessibilityLabel(now: now))
        } else {
            Image(systemName: "hourglass")
                .accessibilityLabel("Countdown")
        }
    }
}
