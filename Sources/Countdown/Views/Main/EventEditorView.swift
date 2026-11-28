import SwiftUI
import CountdownCore

/// Add / edit sheet. Works on a value copy and saves only on "Save".
struct EventEditorView: View {
    @Environment(CountdownStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var event: CountdownEvent
    @State private var useStartDate: Bool
    @State private var showEmojiPicker = false
    @State private var customReminderValue = 2
    @State private var customReminderUnit = 60
    private let isNew: Bool

    @FocusState private var titleFocused: Bool

    init(draft: CountdownEvent) {
        _event = State(initialValue: draft)
        _useStartDate = State(initialValue: draft.startDate != nil)
        isNew = draft.title.isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    HStack(spacing: 10) {
                        Button { showEmojiPicker.toggle() } label: {
                            EmojiBadge(emoji: event.emoji, colorHex: event.colorHex, size: 36)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Emoji: \(event.emoji). Change emoji")
                        .popover(isPresented: $showEmojiPicker, arrowEdge: .bottom) {
                            EmojiPicker(selection: $event.emoji)
                        }
                        TextField("Title", text: $event.title, prompt: Text("What are you counting down to?"))
                            .textFieldStyle(.roundedBorder)
                            .font(.title3)
                            .focused($titleFocused)
                    }

                    Picker("Type", selection: $event.mode) {
                        ForEach(EventMode.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("When") {
                    Toggle("All day", isOn: $event.isAllDay)
                    DatePicker(event.mode == .daysSince ? "Since" : "Date",
                               selection: $event.targetDate,
                               displayedComponents: event.isAllDay ? [.date] : [.date, .hourAndMinute])
                        .environment(\.timeZone, event.timeZone)
                    TimeZonePicker(identifier: $event.timeZoneID)
                    if event.mode == .countdown {
                        Picker("Repeat", selection: frequencyBinding) {
                            ForEach(RecurrenceRule.Frequency.allCases) { Text($0.displayName).tag($0) }
                        }
                        if event.recurrence.isRecurring {
                            Stepper(value: intervalBinding, in: 1...365) {
                                Text(event.recurrence.displayName)
                            }
                            .accessibilityValue(event.recurrence.displayName)
                        }
                    }
                }

                if event.mode == .countdown {
                    Section("Progress") {
                        Toggle("Custom start date", isOn: $useStartDate)
                        if useStartDate {
                            DatePicker("Starts", selection: startDateBinding, displayedComponents: [.date, .hourAndMinute])
                                .environment(\.timeZone, event.timeZone)
                        } else {
                            Text(event.recurrence.isRecurring ? "Progress runs from the previous occurrence." : "Progress runs from when the event was added.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Section("Reminders") {
                        ForEach([ReminderOffset.atTime, .oneDayBefore, .oneWeekBefore]) { r in
                            Toggle(r.displayName, isOn: reminderBinding(r))
                        }
                        ForEach(event.reminders.filter { if case .custom = $0 { return true } else { return false } }) { r in
                            HStack {
                                Text(r.displayName)
                                Spacer()
                                Button("Remove", systemImage: "minus.circle") {
                                    event.reminders.removeAll { $0 == r }
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove reminder \(r.displayName)")
                            }
                        }
                        HStack {
                            Stepper("\(customReminderValue)", value: $customReminderValue, in: 1...999)
                                .fixedSize()
                            Picker("Unit", selection: $customReminderUnit) {
                                Text("minutes").tag(1)
                                Text("hours").tag(60)
                                Text("days").tag(1_440)
                            }
                            .labelsHidden()
                            .fixedSize()
                            Text("before")
                            Spacer()
                            Button("Add") {
                                let r = ReminderOffset(minutesBefore: customReminderValue * customReminderUnit)
                                if !event.reminders.contains(r) { event.reminders.append(r) }
                            }
                        }
                    }
                }

                Section("Appearance") {
                    ColorSwatches(hex: $event.colorHex)
                    Toggle("Show in menu bar", isOn: $event.showInMenuBar)
                    Toggle("Pin to menu bar", isOn: $event.isPinned)
                        .disabled(!event.showInMenuBar)
                        .help("A pinned event always shows in the menu bar, even if another one is sooner.")
                }

                Section("Notes") {
                    TextEditor(text: $event.notes)
                        .frame(minHeight: 60)
                        .font(.body)
                        .accessibilityLabel("Notes")
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                if !event.isValid {
                    Label(validationMessage, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? "Add" : "Save") {
                    if !useStartDate { event.startDate = nil }
                    if !event.showInMenuBar { event.isPinned = false }
                    if store.save(event) { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!event.isValid)
            }
            .padding(12)
        }
        .frame(width: 480, height: 640)
        .onAppear { if isNew { titleFocused = true } }
        .onChange(of: event.isAllDay) { _, allDay in
            if allDay {
                var cal = Calendar(identifier: .gregorian)
                cal.timeZone = event.timeZone
                event.targetDate = cal.startOfDay(for: event.targetDate)
            }
        }
    }

    private var validationMessage: String {
        let e = event.validationErrors
        if e.contains(.emptyTitle) { return "Add a title" }
        if e.contains(.invalidTimeZone) { return "Choose a valid time zone" }
        if e.contains(.startAfterTarget) { return "Start must be before the date" }
        return "Check the date"
    }

    private var frequencyBinding: Binding<RecurrenceRule.Frequency> {
        Binding { event.recurrence.frequency } set: {
            event.recurrence = RecurrenceRule(frequency: $0, interval: event.recurrence.interval)
        }
    }

    private var intervalBinding: Binding<Int> {
        Binding { event.recurrence.interval } set: { event.recurrence.setInterval($0) }
    }

    private var startDateBinding: Binding<Date> {
        Binding { event.startDate ?? min(event.createdAt, event.targetDate) } set: { event.startDate = $0 }
    }

    private func reminderBinding(_ r: ReminderOffset) -> Binding<Bool> {
        Binding { event.reminders.contains(r) } set: { on in
            if on { if !event.reminders.contains(r) { event.reminders.append(r) } } else { event.reminders.removeAll { $0 == r } }
        }
    }
}

private struct ColorSwatches: View {
    @Binding var hex: String

    var body: some View {
        LabeledContent("Color") {
            HStack(spacing: 6) {
                ForEach(EventPalette.colors, id: \.hex) { c in
                    let selected = c.hex.caseInsensitiveCompare(hex) == .orderedSame
                    Button { hex = c.hex } label: {
                        Circle()
                            .fill(Color(hex: c.hex))
                            .frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(.primary.opacity(selected ? 0.8 : 0), lineWidth: 2).padding(-3))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(c.name)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                }
            }
        }
    }
}

/// Searchable time-zone selector.
struct TimeZonePicker: View {
    @Binding var identifier: String
    @State private var showing = false
    @State private var search = ""

    private static let all = TimeZone.knownTimeZoneIdentifiers.sorted()

    var body: some View {
        LabeledContent("Time zone") {
            Button(label(for: identifier)) { showing.toggle() }
                .popover(isPresented: $showing, arrowEdge: .trailing) {
                    VStack(spacing: 8) {
                        TextField("Search", text: $search)
                            .textFieldStyle(.roundedBorder)
                        List {
                            Button("Current (\(TimeZone.current.identifier))") {
                                identifier = TimeZone.current.identifier; showing = false
                            }
                            ForEach(filtered, id: \.self) { id in
                                Button {
                                    identifier = id; showing = false
                                } label: {
                                    HStack {
                                        Text(id.replacingOccurrences(of: "_", with: " "))
                                        Spacer()
                                        Text(Self.offset(id)).foregroundStyle(.secondary).monospacedDigit()
                                        if id == identifier { Image(systemName: "checkmark").accessibilityLabel("Selected") }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .listStyle(.plain)
                    }
                    .padding(10)
                    .frame(width: 320, height: 360)
                }
                .accessibilityLabel("Time zone, \(label(for: identifier))")
        }
    }

    private var filtered: [String] {
        guard !search.isEmpty else { return Self.all }
        return Self.all.filter { $0.replacingOccurrences(of: "_", with: " ").localizedCaseInsensitiveContains(search) }
    }

    private func label(for id: String) -> String {
        "\(id.replacingOccurrences(of: "_", with: " ")) (\(Self.offset(id)))"
    }

    static func offset(_ id: String) -> String {
        guard let tz = TimeZone(identifier: id) else { return "?" }
        let s = tz.secondsFromGMT()
        let sign = s >= 0 ? "+" : "−"
        return String(format: "GMT%@%d:%02d", sign, abs(s) / 3_600, (abs(s) % 3_600) / 60)
    }
}

/// Compact emoji grid with a free-text field for anything else.
struct EmojiPicker: View {
    @Binding var selection: String
    @State private var custom = ""
    @Environment(\.dismiss) private var dismiss

    static let emojis: [String] = [
        "🎉", "🎂", "🎁", "❤️", "💍", "👶", "🎓", "💼", "🚀", "✈️", "🏖️", "🏔️",
        "🎄", "🎃", "🎆", "🥂", "🏃", "⚽️", "🎮", "🎬", "🎵", "📚", "🩺", "🦷",
        "🏠", "🚗", "💰", "📈", "🗓️", "⏰", "⭐️", "🌙", "☀️", "🌱", "🐶", "🐱",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 4), count: 9), spacing: 4) {
                ForEach(Self.emojis, id: \.self) { e in
                    Button {
                        selection = e
                        dismiss()
                    } label: {
                        Text(e).font(.title2).frame(width: 30, height: 30)
                            .background(selection == e ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(e)
                }
            }
            HStack {
                TextField("Any emoji", text: $custom)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(applyCustom)
                Button("Use", action: applyCustom).disabled(custom.isEmpty)
            }
            Text("Tip: press ⌃⌘Space for the system emoji picker.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(width: 310)
    }

    private func applyCustom() {
        guard let first = custom.trimmingCharacters(in: .whitespaces).first else { return }
        selection = String(first)
        dismiss()
    }
}
