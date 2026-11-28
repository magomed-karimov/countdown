import AppKit
import SwiftUI
import UniformTypeIdentifiers
import CountdownCore

/// Settings, shown as native tabs in the Settings window (⌘,) and as one form
/// in the main window's sidebar.
struct SettingsView: View {
    enum Style { case tabs, form }
    var style: Style = .form

    @Environment(CountdownStore.self) private var store
    @Environment(CalendarSync.self) private var calendar
    @Environment(LaunchAtLogin.self) private var launchAtLogin
    @Environment(NotificationScheduler.self) private var notifications

    @State private var confirmClear = false
    @State private var transferMessage: String?

    var body: some View {
        let settings = store.settings
        Group {
            switch style {
            case .tabs:
                TabView {
                    page { general }.tabItem { Label("General", systemImage: "gearshape") }
                    page { menuBar }.tabItem { Label("Menu Bar", systemImage: "menubar.rectangle") }
                    page { reminders }.tabItem { Label("Reminders", systemImage: "bell") }
                    page { calendarSection }.tabItem { Label("Calendar", systemImage: "calendar") }
                    page { data }.tabItem { Label("Data", systemImage: "externaldrive") }
                }
                .frame(minHeight: 300, idealHeight: 340)
            case .form:
                Form {
                    general
                    menuBar
                    reminders
                    calendarSection
                    data
                }
                .formStyle(.grouped)
            }
        }
        .onChange(of: settings.appearanceRaw) { store.settingsChanged() }
        .onChange(of: settings.notificationsEnabled) { store.settingsChanged() }
        .onChange(of: settings.formatRaw) { store.settingsChanged() }
        .onChange(of: settings.customTemplate) { store.settingsChanged() }
        .onChange(of: settings.showCountdownInMenuBar) { store.settingsChanged() }
        .onChange(of: settings.showEmojiInMenuBar) { store.settingsChanged() }
        .onChange(of: settings.showProgressInMenuBar) { store.settingsChanged() }
        .onChange(of: settings.menuBarStyleRaw) { store.settingsChanged() }
        .onChange(of: settings.rotateMenuBar) { store.settingsChanged() }
        .onChange(of: settings.rotationSeconds) { store.settingsChanged() }
        .onChange(of: settings.defaultTimeZoneID) { store.settingsChanged() }
        .onChange(of: settings.defaultReminderMinutes) { store.settingsChanged() }
        .onChange(of: settings.calendarLookaheadDays) { store.settingsChanged(); calendar.sync() }
        .task {
            launchAtLogin.refresh()
            await notifications.refreshPermission()
        }
        .confirmationDialog("Delete all events?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Delete All Events", role: .destructive) {
                // Otherwise the next Calendar change would import everything again.
                if settings.calendarSyncEnabled {
                    settings.calendarSyncEnabled = false
                    calendar.disable(removeImported: false)
                }
                store.clearAll()
                transferMessage = "All events deleted."
            }
        } message: {
            Text(settings.calendarSyncEnabled
                 ? "This removes every event and scheduled reminder and turns off Calendar import. It can’t be undone. Export first if you want a backup."
                 : "This removes every event and scheduled reminder. It can’t be undone. Export first if you want a backup.")
        }
    }

    private func page<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        Form { content() }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
    }

    // MARK: Sections

    @ViewBuilder
    private var general: some View {
        @Bindable var settings = store.settings
        Section {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Toggle("Launch Countdown at login", isOn: Binding(
                    get: { launchAtLogin.isEnabled }, set: { launchAtLogin.set($0) }))
                    .toggleStyle(.checkbox)
                Text(launchAtLogin.needsApproval
                     ? "Approve Countdown in System Settings › General › Login Items."
                     : "Starts quietly in the menu bar when you log in.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 20)
                if let err = launchAtLogin.errorMessage {
                    Text(err).font(.caption).foregroundStyle(.red).padding(.leading, 20)
                }
            }
            Picker("Appearance", selection: $settings.appearanceRaw) {
                ForEach(AppearancePreference.allCases) { Text($0.displayName).tag($0.rawValue) }
            }
            TimeZonePicker(identifier: $settings.defaultTimeZoneID)
        } header: {
            if style == .form { Text("General") }
        } footer: {
            Text("New events use this time zone.").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var menuBar: some View {
        @Bindable var settings = store.settings
        Section {
            Toggle("Show countdown in the menu bar", isOn: $settings.showCountdownInMenuBar)
                .toggleStyle(.checkbox)
            Picker("Style", selection: $settings.menuBarStyleRaw) {
                ForEach(MenuBarStylePreference.allCases) { Text($0.displayName).tag($0.rawValue) }
            }
            .disabled(!settings.showCountdownInMenuBar)
            Toggle("Show the event’s emoji", isOn: $settings.showEmojiInMenuBar)
                .toggleStyle(.checkbox)
                .disabled(!settings.showCountdownInMenuBar || settings.menuBarStyle == .pill)
            Toggle(settings.menuBarStyle == .pill ? "Fill the pill with the time left" : "Show a small bar for the time left",
                   isOn: $settings.showProgressInMenuBar)
                .toggleStyle(.checkbox)
                .disabled(!settings.showCountdownInMenuBar)
            Toggle("Take turns showing each event", isOn: $settings.rotateMenuBar)
                .toggleStyle(.checkbox)
                .disabled(!settings.showCountdownInMenuBar)
            if settings.rotateMenuBar {
                Picker("Switch every", selection: $settings.rotationSeconds) {
                    ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\($0) seconds").tag($0) }
                }
                .disabled(!settings.showCountdownInMenuBar)
            }
            Picker("Format", selection: $settings.formatRaw) {
                ForEach(FormatPreference.allCases) { Text($0.displayName).tag($0.rawValue) }
            }
            if settings.format == .custom {
                TextField("Template", text: $settings.customTemplate, prompt: Text(CountdownStyle.defaultCustomTemplate))
            }
            LabeledContent("Preview") {
                Text(previewLabel(settings.countdownStyle))
                    .monospacedDigit()
                    .padding(.horizontal, DS.Space.s)
                    .padding(.vertical, DS.Space.xxs)
                    .background(DS.surface, in: RoundedRectangle(cornerRadius: DS.Radius.s))
            }
        } header: {
            if style == .form { Text("Menu Bar") }
        } footer: {
            if settings.format == .custom {
                Text("Use {d} days, {h} hours, {m} minutes, or {D} {H} {M} for two digits.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if settings.rotateMenuBar && settings.showCountdownInMenuBar {
                Text("Upcoming events take turns; pinned events take turns among themselves. Pauses while the popover is open or VoiceOver is on.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if !settings.showCountdownInMenuBar {
                Text("Only the hourglass icon is shown.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var reminders: some View {
        @Bindable var settings = store.settings
        Section {
            Toggle("Send reminders", isOn: $settings.notificationsEnabled)
                .toggleStyle(.checkbox)
            if notifications.permission == .denied {
                LabeledContent {
                    Button("Open System Settings") { NotificationScheduler.openSystemSettings() }
                } label: {
                    Label("Notifications are off for Countdown", systemImage: "bell.slash")
                        .foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text("For new events, remind me:")
                ForEach([ReminderOffset.atTime, .oneDayBefore, .oneWeekBefore]) { r in
                    Toggle(r.displayName, isOn: Binding(
                        get: { settings.defaultReminderMinutes.contains(r.minutesBefore) },
                        set: { on in
                            if on { settings.defaultReminderMinutes.append(r.minutesBefore) }
                            else { settings.defaultReminderMinutes.removeAll { $0 == r.minutesBefore } }
                        }))
                        .toggleStyle(.checkbox)
                        .padding(.leading, DS.Space.s)
                }
            }
            .disabled(!settings.notificationsEnabled)
        } header: {
            if style == .form { Text("Reminders") }
        } footer: {
            if notifications.pendingCount > 0 {
                Text("\(notifications.pendingCount) reminders scheduled.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var calendarSection: some View {
        @Bindable var settings = store.settings
        Section {
            Toggle("Import events from Apple Calendar", isOn: Binding(
                get: { settings.calendarSyncEnabled }, set: { toggleCalendar($0) }))
                .toggleStyle(.checkbox)
            if calendar.access == .denied || calendar.access == .restricted {
                LabeledContent {
                    Button("Open Privacy Settings") { CalendarSync.openPrivacySettings() }
                } label: {
                    Label("Calendar access is off", systemImage: "calendar.badge.exclamationmark")
                        .foregroundStyle(.secondary)
                }
            }
            if settings.calendarSyncEnabled && calendar.access == .granted {
                if calendar.calendars.isEmpty {
                    Text("No calendars found.").foregroundStyle(.secondary)
                }
                ForEach(calendar.calendars) { c in
                    Toggle(isOn: Binding(
                        get: { settings.selectedCalendarIDs.contains(c.id) },
                        set: { on in
                            if on { settings.selectedCalendarIDs.append(c.id) }
                            else { settings.selectedCalendarIDs.removeAll { $0 == c.id } }
                            store.settingsChanged()
                            calendar.sync()
                        })) {
                        HStack(spacing: DS.Space.s) {
                            Circle().fill(Color(nsColor: c.color)).frame(width: 8, height: 8).accessibilityHidden(true)
                            Text(c.title)
                            Text(c.source).foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
                Stepper("Look ahead \(settings.calendarLookaheadDays) days",
                        value: $settings.calendarLookaheadDays, in: 7...365, step: 7)
            }
        } header: {
            if style == .form { Text("Apple Calendar") }
        } footer: {
            Group {
                if let last = calendar.lastSync, settings.calendarSyncEnabled {
                    Text("Updated \(last.formatted(date: .omitted, time: .shortened)). Changes in Calendar sync automatically.")
                } else {
                    Text("Countdown asks for Calendar access only when you turn this on. Nothing leaves your Mac.")
                }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var data: some View {
        Section {
            LabeledContent("Backup") {
                HStack {
                    Button("Export…", action: exportJSON)
                    Button("Import…", action: importJSON)
                }
            }
            LabeledContent("Reset") {
                Button("Delete All Events…", role: .destructive) { confirmClear = true }
            }
        } header: {
            if style == .form { Text("Data") }
        } footer: {
            Text(transferMessage ?? "Events are stored only on this Mac. Exports are plain JSON.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Actions

    private func previewLabel(_ style: CountdownStyle) -> String {
        let now = Date.now
        return CountdownFormatter.string(target: now.addingTimeInterval(5 * 3_600 + 32 * 60), now: now,
                                         timeZone: .current, style: style)
    }

    private func toggleCalendar(_ on: Bool) {
        if on {
            Task {
                let ok = await calendar.enable()
                store.settings.calendarSyncEnabled = ok
                if ok && store.settings.selectedCalendarIDs.isEmpty {
                    store.settings.selectedCalendarIDs = calendar.calendars.map(\.id)
                    calendar.sync()
                }
                store.settingsChanged()
            }
        } else {
            store.settings.calendarSyncEnabled = false
            calendar.disable(removeImported: true)
            store.settingsChanged()
        }
    }

    private func exportJSON() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Countdown Export \(Date.now.formatted(.iso8601.year().month().day())).json"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.exportJSON().write(to: url, options: .atomic)
            transferMessage = "Exported \(store.events.count) events."
        } catch {
            transferMessage = "Export failed: \(error.localizedDescription)"
        }
    }

    private func importJSON() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let n = try store.importJSON(Data(contentsOf: url))
            transferMessage = n == 0 ? "Nothing new to import." : "Imported \(n) events."
        } catch {
            transferMessage = (error as? LocalizedError)?.errorDescription ?? "Import failed: \(error.localizedDescription)"
        }
    }
}
