import SwiftUI
import CountdownCore

/// The menu-bar popover: the next event first, then short upcoming and past lists.
struct PopoverView: View {
    @Environment(CountdownStore.self) private var store
    @Environment(MinuteClock.self) private var clock
    @Environment(Router.self) private var router
    @Environment(LaunchAtLogin.self) private var launchAtLogin
    @Environment(RotationClock.self) private var rotation
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    @State private var confirmDelete: CountdownEvent?
    /// Measured height of the lists, so the scroll area gets a real height.
    @State private var listHeight: CGFloat = 0

    var body: some View {
        let now = clock.now
        let groups = store.groups(now: now)
        // The same event the menu bar shows; it stays put while the popover is open.
        let selection = MenuBarRotation.current(from: store.events, now: now, slotDate: rotation.slotDate,
                                                interval: store.settings.rotationInterval)
            .map { EventOccurrence(event: $0.event, occurrence: $0.event.occurrence(onOrAfter: now)) }
        let style = store.settings.countdownStyle
        // Every upcoming countdown (the list scrolls), and the few most recent past ones.
        let upcoming = groups.upcoming.filter { $0.id != selection?.id }
        let past = Array(groups.past.filter { $0.id != selection?.id }.prefix(5))

        VStack(spacing: 0) {
            if let selection {
                // Not a Button: the card holds its own pin and "more" buttons.
                EventCard(item: selection, now: now, style: style, size: .hero,
                          captionOverride: EventSelector.heroCaption(for: selection, events: store.events, now: now)) {
                    IconButton(selection.event.isPinned ? "Unpin from menu bar" : "Pin to menu bar",
                               systemImage: selection.event.isPinned ? "pin.fill" : "pin") {
                        store.togglePin(selection.event.id)
                    }
                    MoreMenu(event: selection.event, actions: actions(for:))
                }
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .onTapGesture { edit(selection.event) }
                .focusable()
                .onKeyPress(.return) { edit(selection.event); return .handled }
                .onKeyPress(.space) { edit(selection.event); return .handled }
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(named: "Edit") { edit(selection.event) }
                .accessibilityActions { actions(for: selection.event) }
                .contextMenu { actions(for: selection.event) }
                .padding(DS.Space.m)
            } else {
                EmptyStateView(addAction: addEvent)
                    .padding(DS.Space.xl)
            }

            if !upcoming.isEmpty || !past.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: DS.Space.l) {
                        if !upcoming.isEmpty { section("Upcoming", upcoming, now: now, style: style) }
                        if !past.isEmpty { section("Past", past, now: now, style: style) }
                    }
                    .padding(.horizontal, DS.Space.s)
                    .padding(.bottom, DS.Space.m)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
                }
                // A bare ScrollView has no height of its own, and the menu-bar window
                // can be sized to the minimum, which hid the list entirely. Give it the
                // content's height, capped so the popover stays short; beyond that it scrolls.
                // Until measured, start from an estimate so the popover doesn't open
                // with a 1pt list and then jump.
                .frame(height: min(listHeight > 0 ? listHeight
                                   : Self.estimatedListHeight(upcoming: upcoming.count, past: past.count),
                                   DS.Size.popoverListMaxHeight))
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(listHeight > DS.Size.popoverListMaxHeight ? .visible : .hidden)
            }

            Divider()
            footer(showsNewEvent: selection != nil || !upcoming.isEmpty || !past.isEmpty)
        }
        .frame(width: DS.Size.popoverWidth)
        .background { keyboardShortcuts }
        .onAppear { rotation.popoverOpen = true }
        .onDisappear { rotation.popoverOpen = false }
        .confirmationDialog("Delete “\(confirmDelete?.title ?? "")”?", isPresented: .init(
            get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let e = confirmDelete { store.delete([e.id]) }
            }
            Button("Archive Instead") {
                if let e = confirmDelete { store.setArchived(e.id, true) }
            }
        } message: {
            Text("This can’t be undone.")
        }
    }

    /// Rough height of the lists before they are measured (row ≈ 44pt).
    static func estimatedListHeight(upcoming: Int, past: Int) -> CGFloat {
        func section(_ n: Int) -> CGFloat { n == 0 ? 0 : 22 + CGFloat(n) * 44 }
        let gap: CGFloat = upcoming > 0 && past > 0 ? DS.Space.l : 0
        return section(upcoming) + section(past) + gap + DS.Space.m
    }

    private func section(_ title: String, _ items: [EventOccurrence], now: Date, style: CountdownStyle) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xxs) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, DS.Space.s)
                .padding(.bottom, DS.Space.xxs)
                .accessibilityAddTraits(.isHeader)
            ForEach(items) { item in
                PopoverRow(item: item, now: now, style: style,
                           open: { edit(item.event) },
                           more: { MoreMenu(event: item.event, actions: actions(for:)) })
                    .contextMenu { actions(for: item.event) }
                    .accessibilityActions { actions(for: item.event) }
            }
        }
    }

    @ViewBuilder
    private func actions(for event: CountdownEvent) -> some View {
        Button("Edit…", systemImage: "pencil") { edit(event) }
        Button(event.isPinned ? "Unpin from Menu Bar" : "Pin to Menu Bar",
               systemImage: event.isPinned ? "pin.slash" : "pin") {
            store.togglePin(event.id)
        }
        Button("Duplicate", systemImage: "plus.square.on.square") { store.duplicate(event.id) }
        Divider()
        Button("Archive", systemImage: "archivebox") { store.setArchived(event.id, true) }
        Button("Delete…", systemImage: "trash", role: .destructive) { confirmDelete = event }
    }

    /// ⌘, and ⌘Q must work without opening the ⚙ menu, so they're bound here.
    private var keyboardShortcuts: some View {
        ZStack {
            Button("Settings") { NSApp.activate(ignoringOtherApps: true); openSettings() }
                .keyboardShortcut(",")
            Button("Quit") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private func footer(showsNewEvent: Bool) -> some View {
        HStack(spacing: DS.Space.xs) {
            if showsNewEvent {
            Button(action: addEvent) {
                Label("New Event", systemImage: "plus")
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, DS.Space.s)
                    .frame(height: DS.Size.iconButton)
                    .contentShape(Rectangle())
            }
            .buttonStyle(HoverButtonStyle())
            .keyboardShortcut("n")
            }
            Spacer()
            IconButton("Open Countdown (⌘O)", systemImage: "macwindow", action: openMain)
                .keyboardShortcut("o")
            Menu {
                Button("Settings…") {
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                }
                .keyboardShortcut(",")
                Toggle("Launch at Login", isOn: Binding(
                    get: { launchAtLogin.isEnabled }, set: { launchAtLogin.set($0) }))
                Divider()
                Button("Quit Countdown") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: DS.Size.iconButton, height: DS.Size.iconButton)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .foregroundStyle(.secondary)
            .help("Settings, launch at login, quit")
            .accessibilityLabel("Options")
        }
        .padding(.horizontal, DS.Space.s)
        .padding(.vertical, DS.Space.xs + DS.Space.xxs)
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

/// A row that opens the editor on click, with a "more" menu revealed on hover.
private struct PopoverRow<More: View>: View {
    let item: EventOccurrence
    let now: Date
    let style: CountdownStyle
    let open: () -> Void
    @ViewBuilder var more: () -> More
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            EventRow(item: item, now: now, style: style)
                .padding(.horizontal, DS.Space.s)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the editor")
        // The ••• floats over the trailing edge on hover, so rows stay aligned
        // with the card above and nothing shifts.
        .overlay(alignment: .trailing) {
            more()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous))
                .padding(.trailing, DS.Space.xs)
                .opacity(hovering ? 1 : 0)
                .allowsHitTesting(hovering)
        }
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                .fill(hovering ? DS.hoverFill : .clear)
        )
        .onHover { hovering = $0 }
        .motion(DS.Motion.hover, value: hovering)
    }
}

/// Visible "•••" menu so actions never depend on right-click.
private struct MoreMenu<Actions: View>: View {
    let event: CountdownEvent
    @ViewBuilder let actions: (CountdownEvent) -> Actions

    var body: some View {
        Menu { actions(event) } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .medium))
                .frame(width: DS.Size.iconButton, height: DS.Size.iconButton)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.secondary)
        .help("More actions")
        .accessibilityLabel("More actions for \(event.title)")
    }
}

private struct EmptyStateView: View {
    let addAction: () -> Void
    @Environment(LaunchAtLogin.self) private var launchAtLogin

    var body: some View {
        VStack(spacing: DS.Space.m) {
            Image(systemName: "hourglass")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(spacing: DS.Space.xs) {
                Text("Nothing to count down to").font(.headline)
                Text("Add a date you’re looking forward to, and it’ll appear next to the clock.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button("Add Event", action: addAction)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("n")
            Toggle("Launch at login", isOn: Binding(
                get: { launchAtLogin.isEnabled }, set: { launchAtLogin.set($0) }))
                .toggleStyle(.checkbox)
                .font(.callout)
                .padding(.top, DS.Space.xs)
        }
        .frame(maxWidth: .infinity)
    }
}
