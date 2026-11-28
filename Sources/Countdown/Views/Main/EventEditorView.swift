import SwiftUI
import CountdownCore

/// Add / edit sheet. Works on a value copy and saves only on "Add"/"Save".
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
            header
            Divider()
            Form {
                Section {
                    Picker("Type", selection: $event.mode) {
                        ForEach(EventMode.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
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
                                LabeledContent("Every", value: event.recurrence.displayName)
                            }
                            .accessibilityValue(event.recurrence.displayName)
                        }
                    }
                }

                if event.mode == .countdown {
                    Section {
                        ForEach([ReminderOffset.atTime, .oneDayBefore, .oneWeekBefore]) { r in
                            Toggle(r.displayName, isOn: reminderBinding(r))
                                .toggleStyle(.checkbox)
                        }
                        ForEach(customReminders) { r in
                            HStack {
                                Toggle(r.displayName, isOn: reminderBinding(r))
                                    .toggleStyle(.checkbox)
                                Spacer()
                                Button("Remove", systemImage: "xmark.circle.fill") {
                                    event.reminders.removeAll { $0 == r }
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .foregroundStyle(.tertiary)
                                .accessibilityLabel("Remove reminder \(r.displayName)")
                            }
                        }
                        LabeledContent("Custom") {
                            HStack(spacing: DS.Space.s) {
                                TextField("Amount", value: $customReminderValue, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 48)
                                    .multilineTextAlignment(.trailing)
                                    .labelsHidden()
                                Picker("Unit", selection: $customReminderUnit) {
                                    Text("minutes before").tag(1)
                                    Text("hours before").tag(60)
                                    Text("days before").tag(1_440)
                                }
                                .labelsHidden()
                                .fixedSize()
                                Button("Add") {
                                    let r = ReminderOffset(minutesBefore: max(1, customReminderValue) * customReminderUnit)
                                    if !event.reminders.contains(r) { event.reminders.append(r) }
                                }
                            }
                        }
                    } header: {
                        Text("Reminders")
                    }

                    Section {
                        Toggle("Custom start date", isOn: $useStartDate)
                        if useStartDate {
                            DatePicker("Starts", selection: startDateBinding, displayedComponents: [.date, .hourAndMinute])
                                .environment(\.timeZone, event.timeZone)
                        }
                    } header: {
                        Text("Progress")
                    } footer: {
                        if !useStartDate {
                            Text(event.recurrence.isRecurring ? "The bar fills from the previous occurrence." : "The bar fills from when you added the event.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Menu bar") {
                    Toggle("Show in menu bar", isOn: $event.showInMenuBar)
                        .toggleStyle(.checkbox)
                    Toggle("Always show this event (pin)", isOn: $event.isPinned)
                        .toggleStyle(.checkbox)
                        .disabled(!event.showInMenuBar)
                }

                Section("Notes") {
                    TextField("Notes", text: $event.notes, prompt: Text("Optional"), axis: .vertical)
                        .lineLimit(3...6)
                        .labelsHidden()
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            Divider()
            footer
        }
        .frame(width: 460, height: 700)
        .onAppear { if isNew { titleFocused = true } }
        .onChange(of: event.isAllDay) { _, allDay in
            if allDay {
                var cal = Calendar(identifier: .gregorian)
                cal.timeZone = event.timeZone
                event.targetDate = cal.startOfDay(for: event.targetDate)
            }
        }
    }

    /// Emoji, title and color: the identity of the event, kept above the form.
    private var header: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text(isNew ? "New Event" : "Edit Event")
                .font(.headline)
            EventCard(item: EventOccurrence(event: event, occurrence: event.occurrence(onOrAfter: .now)),
                      now: .now, style: store.settings.countdownStyle, size: .preview)
                .accessibilityLabel("Preview: \(event.title)")
            HStack(spacing: DS.Space.m) {
                Button { showEmojiPicker.toggle() } label: {
                    EventEmoji(emoji: event.emoji, size: 40)
                        .background(Color(hex: event.colorHex).opacity(0.14),
                                    in: RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Choose emoji")
                .accessibilityLabel("Emoji \(event.emoji). Choose emoji")
                .popover(isPresented: $showEmojiPicker, arrowEdge: .bottom) {
                    EmojiPicker(selection: $event.emoji)
                }
                TextField("Title", text: $event.title, prompt: Text("What are you counting down to?"))
                    .textFieldStyle(.plain)
                    .font(.title3.weight(.medium))
                    .focused($titleFocused)
                    .labelsHidden()
                    .accessibilityLabel("Title")
            }
            ColorSwatches(hex: $event.colorHex)
        }
        .padding(DS.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footer: some View {
        HStack {
            if !event.isValid {
                Label(validationMessage, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(isNew ? "Add Event" : "Save") {
                if !useStartDate { event.startDate = nil }
                if !event.showInMenuBar { event.isPinned = false }
                if store.save(event) { dismiss() }
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .disabled(!event.isValid)
        }
        .padding(DS.Space.m)
    }

    private var customReminders: [ReminderOffset] {
        event.reminders.filter { if case .custom = $0 { true } else { false } }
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

/// Color choices as a row of swatches with names for VoiceOver.
private struct ColorSwatches: View {
    @Binding var hex: String

    var body: some View {
        HStack(spacing: DS.Space.s) {
            ForEach(EventPalette.colors, id: \.hex) { c in
                let selected = c.hex.caseInsensitiveCompare(hex) == .orderedSame
                Button { hex = c.hex } label: {
                    Circle()
                        .fill(Color(hex: c.hex))
                        .frame(width: 16, height: 16)
                        .padding(3)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(selected ? 0.55 : 0), lineWidth: 1.5))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(c.name)
                .accessibilityLabel(c.name)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Color")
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
