import AppKit
import SwiftUI
import UniformTypeIdentifiers
import CountdownCore

struct SettingsView: View {
    @Environment(CountdownStore.self) private var store
    @Environment(CalendarSync.self) private var calendar
    @Environment(LaunchAtLogin.self) private var launchAtLogin
    @Environment(NotificationScheduler.self) private var notifications

    @State private var confirmClear = false
    @State private var transferMessage: String?

    var body: some View {
        @Bindable var settings = store.settings
        Form {
            Section("General") {
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin.isEnabled }, set: { launchAtLogin.set($0) }))
                if launchAtLogin.needsApproval {
                    Text("Approve Countdown in System Settings › General › Login Items.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let err = launchAtLogin.errorMessage {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
                Picker("Appearance", selection: $settings.appearanceRaw) {
                    ForEach(AppearancePreference.allCases) { Text($0.displayName).tag($0.rawValue) }
                }
                TimeZonePicker(identifier: $settings.defaultTimeZoneID)
                    .help("Used for new events.")
            }

            Section("Menu Bar") {
                Toggle("Show countdown in menu bar", isOn: $settings.showCountdownInMenuBar)
                Toggle("Show emoji", isOn: $settings.showEmojiInMenuBar)
                    .disabled(!settings.showCountdownInMenuBar)
                Picker("Format", selection: $settings.formatRaw) {
                    ForEach(FormatPreference.allCases) { Text($0.displayName).tag($0.rawValue) }
                }
                if settings.format == .custom {
                    TextField("Template", text: $settings.customTemplate, prompt: Text(CountdownStyle.defaultCustomTemplate))
                    Text("Use {d} days, {h} hours, {m} minutes, or {D} {H} {M} for two digits. Past events show “3d ago”.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                LabeledContent("Preview") {
                    Text(previewLabel(settings.countdownStyle)).monospacedDigit()
                }
            }

            Section("Notifications") {
                Toggle("Enable reminders", isOn: $settings.notificationsEnabled)
                if notifications.permission == .denied {
                    HStack {
                        Label("Notifications are turned off for Countdown.", systemImage: "bell.slash")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open System Settings") { NotificationScheduler.openSystemSettings() }
                    }
                }
                LabeledContent("Default for new events") {
                    Menu(defaultReminderSummary(settings.defaultReminderMinutes)) {
                        ForEach([ReminderOffset.atTime, .oneDayBefore, .oneWeekBefore]) { r in
                            Toggle(r.displayName, isOn: Binding(
                                get: { settings.defaultReminderMinutes.contains(r.minutesBefore) },
                                set: { on in
                                    if on { settings.defaultReminderMinutes.append(r.minutesBefore) }
                                    else { settings.defaultReminderMinutes.removeAll { $0 == r.minutesBefore } }
                                }))
                        }
                    }
                    .fixedSize()
                }
                if notifications.pendingCount > 0 {
                    Text("\(notifications.pendingCount) reminders scheduled.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Apple Calendar") {
                Toggle("Import events from Calendar", isOn: Binding(
                    get: { settings.calendarSyncEnabled },
                    set: { on in toggleCalendar(on) }))
                switch calendar.access {
                case .denied, .restricted:
                    HStack {
                        Label("Calendar access is off.", systemImage: "calendar.badge.exclamationmark")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Privacy Settings") { CalendarSync.openPrivacySettings() }
                    }
                default: EmptyView()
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
                            HStack(spacing: 6) {
                                Circle().fill(Color(nsColor: c.color)).frame(width: 9, height: 9).accessibilityHidden(true)
                                Text(c.title)
                                Text(c.source).foregroundStyle(.secondary).font(.caption)
                            }
                        }
                    }
                    Stepper("Look ahead \(settings.calendarLookaheadDays) days",
                            value: $settings.calendarLookaheadDays, in: 7...365, step: 7)
                    if let last = calendar.lastSync {
                        Text("Last updated \(last.formatted(date: .omitted, time: .shortened)). Updates automatically when Calendar changes.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Section("Data") {
                HStack {
                    Button("Export JSON…", action: exportJSON)
                    Button("Import JSON…", action: importJSON)
                    Spacer()
                    Button("Clear All Data…", role: .destructive) { confirmClear = true }
                }
                if let transferMessage {
                    Text(transferMessage).font(.caption).foregroundStyle(.secondary)
                }
                Text("Everything is stored only on this Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.appearanceRaw) { store.settingsChanged() }
        .onChange(of: settings.notificationsEnabled) { store.settingsChanged() }
        .onChange(of: settings.formatRaw) { store.settingsChanged() }
        .onChange(of: settings.customTemplate) { store.settingsChanged() }
        .onChange(of: settings.showCountdownInMenuBar) { store.settingsChanged() }
        .onChange(of: settings.showEmojiInMenuBar) { store.settingsChanged() }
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

    private func previewLabel(_ style: CountdownStyle) -> String {
        let now = Date.now
        return CountdownFormatter.string(target: now.addingTimeInterval(5 * 3_600 + 32 * 60), now: now,
                                         timeZone: .current, style: style)
    }

    private func defaultReminderSummary(_ minutes: [Int]) -> String {
        if minutes.isEmpty { return "None" }
        return minutes.sorted().map { ReminderOffset(minutesBefore: $0).displayName }.joined(separator: ", ")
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
