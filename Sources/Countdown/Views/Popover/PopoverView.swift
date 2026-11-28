import SwiftUI
import CountdownCore

/// The menu-bar popover: next event first, then short upcoming and past lists.
struct PopoverView: View {
    @Environment(CountdownStore.self) private var store
    @Environment(MinuteClock.self) private var clock
    @Environment(Router.self) private var router
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    @State private var confirmDelete: CountdownEvent?

    var body: some View {
        let now = clock.now
        let groups = store.groups(now: now)
        let selection = store.menuBarSelection(now: now)
        let style = store.settings.countdownStyle

        VStack(spacing: 0) {
            if let selection {
                HeroCard(item: selection, now: now, style: style)
                    .overlay(alignment: .topTrailing) {
                        HStack(spacing: 2) {
                            Button {
                                withAnimation { store.togglePin(selection.event.id) }
                            } label: {
                                Image(systemName: selection.event.isPinned ? "pin.fill" : "pin")
                                    .frame(width: 24, height: 22)
                            }
                            .buttonStyle(RowButtonStyle())
                            .help(selection.event.isPinned ? "Unpin from menu bar" : "Pin to menu bar")
                            .accessibilityLabel(selection.event.isPinned ? "Unpin \(selection.event.title)" : "Pin \(selection.event.title)")
                            moreMenu(for: selection.event)
                        }
                        .foregroundStyle(.secondary)
                        .padding(8)
                    }
                    .padding(12)
                    .contextMenu { actions(for: selection.event) }
            } else {
                EmptyStateView(addAction: addEvent)
                    .padding(24)
            }

            let upcoming = groups.upcoming.filter { $0.id != selection?.id }.prefix(6)
            let past = groups.past.filter { $0.id != selection?.id }.prefix(3)
            if !upcoming.isEmpty || !past.isEmpty {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        if !upcoming.isEmpty {
                            SectionLabel("Upcoming")
                            ForEach(Array(upcoming)) { item in
                                rowButton(item, now: now, style: style)
                            }
                        }
                        if !past.isEmpty {
                            SectionLabel("Past").padding(.top, 6)
                            ForEach(Array(past)) { item in
                                rowButton(item, now: now, style: style, compact: true)
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                }
                .frame(maxHeight: 300)
                .scrollBounceBehavior(.basedOnSize)
            }

            Divider()
            footer
        }
        .frame(width: 340)
        .confirmationDialog("Delete “\(confirmDelete?.title ?? "")”?", isPresented: .init(
            get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let e = confirmDelete { withAnimation { store.delete([e.id]) } }
            }
            Button("Archive Instead") {
                if let e = confirmDelete { withAnimation { store.setArchived(e.id, true) } }
            }
        } message: {
            Text("This can’t be undone.")
        }
    }

    private func rowButton(_ item: EventOccurrence, now: Date, style: CountdownStyle, compact: Bool = false) -> some View {
        HoverRow {
            Button { edit(item.event) } label: {
                EventRow(item: item, now: now, style: style, compact: compact)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityHint("Opens the editor")
        } trailing: {
            moreMenu(for: item.event)
        }
        .contextMenu { actions(for: item.event) }
        .accessibilityActions { actions(for: item.event) }
    }

    /// Visible "•••" menu so pin, duplicate, archive and delete don't rely on right-click.
    private func moreMenu(for event: CountdownEvent) -> some View {
        Menu {
            actions(for: event)
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(width: 24, height: 22)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More actions")
        .accessibilityLabel("More actions for \(event.title)")
    }

    @ViewBuilder
    private func actions(for event: CountdownEvent) -> some View {
        Button("Edit…", systemImage: "pencil") { edit(event) }
        Button(event.isPinned ? "Unpin from Menu Bar" : "Pin to Menu Bar",
               systemImage: event.isPinned ? "pin.slash" : "pin") {
            withAnimation { store.togglePin(event.id) }
        }
        Button("Duplicate", systemImage: "plus.square.on.square") { store.duplicate(event.id) }
        Divider()
        Button("Archive", systemImage: "archivebox") { withAnimation { store.setArchived(event.id, true) } }
        Button("Delete…", systemImage: "trash", role: .destructive) { confirmDelete = event }
    }

    private var footer: some View {
        HStack(spacing: 2) {
            FooterButton("Add Event", systemImage: "plus", action: addEvent)
                .keyboardShortcut("n")
            Spacer()
            FooterButton("Open Countdown", systemImage: "macwindow") { openMain() }
                .keyboardShortcut("o")
            FooterButton("Settings", systemImage: "gearshape") {
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }
            .keyboardShortcut(",")
            FooterButton("Quit Countdown", systemImage: "power") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    private func openMain() {
        openWindow(id: WindowID.main)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func addEvent() {
        router.editing = store.newEventDraft()
        openMain()
    }

    private func edit(_ event: CountdownEvent) {
        router.editing = event
        openMain()
    }
}

private struct HeroCard: View {
    let item: EventOccurrence
    let now: Date
    let style: CountdownStyle

    var body: some View {
        let tint = Color(hex: item.event.colorHex)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                EmojiBadge(emoji: item.event.emoji, colorHex: item.event.colorHex, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(item.event.title)
                            .font(.headline)
                            .lineLimit(2)
                        if item.event.isPinned {
                            Image(systemName: "pin.fill").font(.caption).foregroundStyle(.secondary)
                                .accessibilityLabel("Pinned")
                        }
                    }
                    Text(EventDateText.string(for: item))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            // Leave room for the pin and "more" buttons overlaid at the top right.
            .padding(.trailing, 56)
            Text(item.label(now: now, style: style))
                .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: item.label(now: now, style: style))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            if item.event.mode == .countdown {
                CountdownProgressBar(
                    fraction: ProgressCalculator.fraction(for: item.event, occurrence: item.occurrence, now: now),
                    tint: tint)
            } else {
                Text("since \(item.event.targetDate.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.background.secondary)
                .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(tint.opacity(0.25), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Next: \(item.accessibilityLabel(now: now))")
        .accessibilityHint(EventDateText.string(for: item))
    }
}

private struct EmptyStateView: View {
    let addAction: () -> Void
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "hourglass")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("No events yet").font(.headline)
            Text("Add a date you’re looking forward to.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Add Event", action: addAction)
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct SectionLabel: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .padding(.horizontal, 6)
            .padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct FooterButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    init(_ title: String, systemImage: String, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(width: 28, height: 24)
        }
        .buttonStyle(RowButtonStyle())
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Shows the trailing "more" menu on hover. VoiceOver and keyboard users get the
/// same actions through the row's accessibility actions and context menu.
private struct HoverRow<Content: View, Trailing: View>: View {
    @ViewBuilder var content: Content
    @ViewBuilder var trailing: Trailing
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 0) {
            content
            trailing
                .opacity(hovering ? 1 : 0)
                .foregroundStyle(.secondary)
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

struct RowButtonStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.12 : hovering ? 0.07 : 0))
            )
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
