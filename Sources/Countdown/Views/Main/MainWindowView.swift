import SwiftUI
import CountdownCore

enum SidebarSection: String, CaseIterable, Identifiable, Hashable {
    case upcoming, today, past, all, archived, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .upcoming: "Upcoming"
        case .today: "Today"
        case .past: "Past"
        case .all: "All Events"
        case .archived: "Archived"
        case .settings: "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .upcoming: "hourglass"
        case .today: "sun.max"
        case .past: "clock.arrow.circlepath"
        case .all: "tray.full"
        case .archived: "archivebox"
        case .settings: "gearshape"
        }
    }
}

struct MainWindowView: View {
    @Environment(CountdownStore.self) private var store
    @Environment(MinuteClock.self) private var clock
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationSplitView {
            List(selection: $router.section) {
                Section {
                    ForEach([SidebarSection.upcoming, .today, .past, .all, .archived]) { s in
                        Label(s.title, systemImage: s.systemImage)
                            .badge(count(for: s))
                            .tag(s)
                    }
                }
                Section {
                    Label(SidebarSection.settings.title, systemImage: SidebarSection.settings.systemImage)
                        .tag(SidebarSection.settings)
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 260)
        } detail: {
            if router.section == .settings {
                SettingsView(style: .form)
                    .navigationTitle("Settings")
            } else {
                EventListView(section: router.section)
            }
        }
        .sheet(item: $router.editing) { draft in
            EventEditorView(draft: draft)
                .environment(store)
        }
        .alert("Something went wrong", isPresented: .init(
            get: { store.lastError != nil }, set: { if !$0 { store.dismissError() } })
        ) {
            Button("OK", role: .cancel) { store.dismissError() }
        } message: {
            Text(store.lastError ?? "")
        }
    }

    private func count(for section: SidebarSection) -> Int {
        let g = store.groups(now: clock.now)
        return switch section {
        case .upcoming: g.upcoming.count
        case .today: g.today.count
        case .past: g.past.count
        case .all: g.all.count
        case .archived: g.archived.count
        case .settings: 0
        }
    }
}

struct EventListView: View {
    let section: SidebarSection
    @Environment(CountdownStore.self) private var store
    @Environment(MinuteClock.self) private var clock
    @Environment(Router.self) private var router

    @State private var query = EventQuery()
    @State private var selection = Set<UUID>()
    @State private var confirmDelete: Set<UUID> = []
    @AppStorage("eventLayout") private var layout = "gallery"

    var body: some View {
        let now = clock.now
        let items = query.apply(to: source(now: now))
        let style = store.settings.countdownStyle

        Group {
            if items.isEmpty {
                ContentUnavailableView {
                    Label(query.searchText.isEmpty ? "No \(section.title.lowercased()) events" : "No results",
                          systemImage: query.searchText.isEmpty ? section.systemImage : "magnifyingglass")
                } description: {
                    Text(query.searchText.isEmpty ? "Events you add will show up here." : "Try a different search or filter.")
                } actions: {
                    if query.searchText.isEmpty && section != .archived {
                        Button("Add Event") { router.editing = store.newEventDraft() }
                    }
                }
            } else if layout == "gallery" {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 320), spacing: DS.Space.l)],
                              spacing: DS.Space.l) {
                        ForEach(items) { item in
                            Button { router.editing = item.event } label: {
                                EventCard(item: item, now: now, style: style, size: .tile)
                            }
                            .buttonStyle(CardButtonStyle())
                            .contextMenu { menu(for: [item.id]) }
                            .accessibilityActions { menu(for: [item.id]) }
                        }
                    }
                    .padding(DS.Space.xl)
                    .motion(DS.Motion.change, value: items.map(\.id))
                }
            } else {
                List(selection: $selection) {
                    ForEach(items) { item in
                        MainRow(item: item, now: now, style: style)
                            .tag(item.id)
                            .listRowInsets(EdgeInsets(top: DS.Space.xs, leading: DS.Space.m,
                                                      bottom: DS.Space.xs, trailing: DS.Space.m))
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: false))
                .motion(DS.Motion.change, value: items.map(\.id))
                .contextMenu(forSelectionType: UUID.self) { ids in
                    menu(for: ids)
                } primaryAction: { ids in
                    if let id = ids.first, let e = store.event(id: id) { router.editing = e }
                }
                .onDeleteCommand { if !selection.isEmpty { confirmDelete = selection } }
            }
        }
        .navigationTitle(section.title)
        .navigationSubtitle(subtitle(count: items.count))
        .searchable(text: $query.searchText, placement: .toolbar, prompt: "Search events")
        .toolbar {
            ToolbarItem {
                Picker("Layout", selection: $layout) {
                    Label("Gallery", systemImage: "square.grid.2x2").tag("gallery")
                    Label("List", systemImage: "list.bullet").tag("list")
                }
                .pickerStyle(.segmented)
                .help("Show events as cards or as a list")
            }
            ToolbarItemGroup {
                Menu {
                    Picker("Show", selection: $query.filter) {
                        ForEach(EventQuery.Filter.allCases) { Text($0.displayName).tag($0) }
                    }
                    Picker("Sort", selection: $query.sort) {
                        ForEach(EventQuery.Sort.allCases) { Text($0.displayName).tag($0) }
                    }
                } label: {
                    Label("Filter and Sort", systemImage: query.filter == .all
                          ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
                .help("Filter and sort")

                Button {
                    router.editing = store.newEventDraft()
                } label: {
                    Label("Add Event", systemImage: "plus")
                }
                .help("Add event (⌘N)")
            }
        }
        .confirmationDialog(confirmDelete.count == 1 ? "Delete this event?" : "Delete \(confirmDelete.count) events?",
                            isPresented: .init(get: { !confirmDelete.isEmpty }, set: { if !$0 { confirmDelete = [] } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                withAnimation { store.delete(confirmDelete) }
                selection.subtract(confirmDelete)
                confirmDelete = []
            }
        } message: {
            Text("This can’t be undone. Archive keeps an event without showing it.")
        }
    }

    private func source(now: Date) -> [EventOccurrence] {
        let g = store.groups(now: now)
        return switch section {
        case .upcoming: g.upcoming
        case .today: g.today
        case .past: g.past
        case .all: g.all
        case .archived: g.archived
        case .settings: []
        }
    }

    private func subtitle(count: Int) -> String {
        count == 1 ? "1 event" : "\(count) events"
    }

    @ViewBuilder
    private func menu(for ids: Set<UUID>) -> some View {
        let events = ids.compactMap(store.event(id:))
        if events.count == 1, let e = events.first {
            Button("Edit…", systemImage: "pencil") { router.editing = e }
            Button(e.isPinned ? "Unpin from Menu Bar" : "Pin to Menu Bar", systemImage: e.isPinned ? "pin.slash" : "pin") {
                withAnimation { store.togglePin(e.id) }
            }
            Button("Duplicate", systemImage: "plus.square.on.square") { store.duplicate(e.id) }
            Divider()
        }
        if !events.isEmpty {
            let allArchived = events.allSatisfy(\.isArchived)
            Button(allArchived ? "Unarchive" : "Archive", systemImage: allArchived ? "tray.and.arrow.up" : "archivebox") {
                withAnimation { events.forEach { store.setArchived($0.id, !allArchived) } }
            }
            Button("Delete…", systemImage: "trash", role: .destructive) { confirmDelete = ids }
        }
    }
}

/// Native list row: color dot, emoji, title and date, countdown and a slim progress bar.
private struct MainRow: View {
    let item: EventOccurrence
    let now: Date
    let style: CountdownStyle

    var body: some View {
        HStack(spacing: DS.Space.m) {
            Circle()
                .fill(Color(hex: item.event.colorHex))
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            EventRow(item: item, now: now, style: style)
            if item.event.mode == .countdown, item.occurrence > now {
                CountdownProgressBar(
                    fraction: ProgressCalculator.fraction(for: item.event, occurrence: item.occurrence, now: now),
                    tint: Color(hex: item.event.colorHex))
                    .frame(width: 64)
            } else {
                Color.clear.frame(width: 64, height: 4)
            }
        }
        .padding(.vertical, DS.Space.xxs)
    }
}

/// Cards lift slightly on hover and press; no layout shift.
struct CardButtonStyle: ButtonStyle {
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.98 : (hovering ? 1.015 : 1)))
            .brightness(hovering ? 0.03 : 0)
            .onHover { hovering = $0 }
            .motion(DS.Motion.hover, value: hovering)
            .motion(DS.Motion.hover, value: configuration.isPressed)
    }
}
