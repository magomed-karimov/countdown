import SwiftUI
import CountdownCore

/// Date and time entry for the editor: a calendar you can open, a separate time
/// field, a "type a date" field ("next Friday 7pm", "in 3 weeks", "Dec 25")
/// and one-click quick picks. All in the event's own time zone.
struct DateEntry: View {
    @Binding var date: Date
    @Binding var isAllDay: Bool
    let mode: EventMode
    let timeZone: TimeZone

    @State private var showCalendar = false
    @State private var typed = ""
    @State private var typedError: String?
    @FocusState private var typingFocused: Bool

    var body: some View {
        LabeledContent(mode == .daysSince ? "Since" : "Date") {
            HStack(spacing: DS.Space.s) {
                Button { showCalendar.toggle() } label: {
                    Label(dayText, systemImage: "calendar")
                        .labelStyle(.titleAndIcon)
                }
                .help("Pick a day on the calendar")
                .accessibilityLabel("Date, \(dayText). Opens a calendar")
                .popover(isPresented: $showCalendar, arrowEdge: .bottom) { calendarPopover }

                if !isAllDay {
                    DatePicker("Time", selection: $date, displayedComponents: [.hourAndMinute])
                        .datePickerStyle(.field)
                        .labelsHidden()
                        .environment(\.timeZone, timeZone)
                        .frame(minWidth: 92)
                }
            }
        }

        VStack(alignment: .leading, spacing: DS.Space.s) {
            LabeledContent("Or type it") {
                TextField("Or type it", text: $typed, prompt: Text("next Friday 7pm, in 3 weeks, Dec 25"))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .focused($typingFocused)
                    .onSubmit(applyTyped)
                    .onChange(of: typed) { typedError = nil }
                    .onKeyPress(.escape) { typed = ""; typedError = nil; return .handled }
            }
            if let typedError {
                Label(typedError, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if let preview = typedPreview {
                Text("Press Return for \(preview)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            quickPicks
            if let warning = DateInput.pastWarning(for: date, mode: mode, now: .now) {
                Label(warning, systemImage: "clock.badge.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var quickPicks: some View {
        // Wraps onto a second line instead of clipping.
        FlowLayout(spacing: DS.Space.xs + DS.Space.xxs) {
                ForEach(DateInput.quickPicks(now: .now, timeZone: timeZone, keepingTimeOf: date)) { pick in
                    let selected = eventCalendar.isDate(pick.date, inSameDayAs: date)
                    Button(pick.title) { date = pick.date }
                        .buttonStyle(ChipStyle(selected: selected))
                        .help(format(pick.date))
                        .accessibilityLabel("\(pick.title), \(format(pick.date))")
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                }
        }
    }

    private var eventCalendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }

    private var calendarPopover: some View {
        VStack(alignment: .trailing, spacing: DS.Space.s) {
            DatePicker("Day", selection: $date, displayedComponents: [.date])
                .datePickerStyle(.graphical)
                .labelsHidden()
                .environment(\.timeZone, timeZone)
            Button("Done") { showCalendar = false }
                .keyboardShortcut(.defaultAction)
        }
        .padding(DS.Space.m)
    }

    private var typedPreview: String? {
        guard !typed.trimmingCharacters(in: .whitespaces).isEmpty,
              let r = DateInput.parse(typed, now: .now, timeZone: timeZone, keepingTimeOf: date) else { return nil }
        return format(r.date, withTime: r.hasTime || !isAllDay)
    }

    private func applyTyped() {
        let text = typed.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        guard let r = DateInput.parse(text, now: .now, timeZone: timeZone, keepingTimeOf: date) else {
            typedError = DateInput.errorMessage(for: text)   // keep the text so it can be fixed
            return
        }
        if r.hasTime { isAllDay = false }
        date = r.date
        typed = ""
        typedError = nil
    }

    private var dayText: String {
        let f = DateFormatter()
        f.timeZone = timeZone
        f.setLocalizedDateFormatFromTemplate("EEE d MMM yyyy")
        return f.string(from: date)
    }

    private func format(_ d: Date, withTime: Bool = false) -> String {
        let f = DateFormatter()
        f.timeZone = timeZone
        f.setLocalizedDateFormatFromTemplate(withTime ? "EEE d MMM yyyy jj:mm" : "EEE d MMM yyyy")
        return f.string(from: d)
    }
}

/// Small rounded chip; tinted when it matches the current date.
struct ChipStyle: ButtonStyle {
    var selected = false
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout)
            .padding(.horizontal, DS.Space.s + DS.Space.xxs)
            .padding(.vertical, DS.Space.xs)
            .foregroundStyle(selected ? Color.accentColor : .primary)
            .background(
                Capsule().fill(selected ? Color.accentColor.opacity(0.15)
                               : (configuration.isPressed ? DS.pressedFill : hovering ? DS.hoverFill : DS.surface))
            )
            .overlay(Capsule().strokeBorder(selected ? Color.accentColor.opacity(0.5) : .clear, lineWidth: 1))
            .contentShape(Capsule())
            .onHover { hovering = $0 }
            .motion(DS.Motion.hover, value: hovering)
    }
}

/// Lays children out left to right, wrapping to new lines as needed.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > maxWidth { x = 0; y += lineHeight + spacing; lineHeight = 0 }
            x += s.width + spacing
            widest = max(widest, x - spacing)
            lineHeight = max(lineHeight, s.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX { x = bounds.minX; y += lineHeight + spacing; lineHeight = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            lineHeight = max(lineHeight, s.height)
        }
    }
}
