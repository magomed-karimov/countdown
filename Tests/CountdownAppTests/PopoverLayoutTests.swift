import AppKit
import SwiftData
import SwiftUI
import Testing
@testable import Countdown
@testable import CountdownCore

/// The popover sizes itself to its content (MenuBarExtra .window style), so a
/// list inside a ScrollView must still get a real height there.
@Suite("Popover layout", .serialized)
@MainActor
struct PopoverLayoutTests {
    func minimumHeight(eventCount: Int) throws -> CGFloat {
        _ = NSApplication.shared
        let container = try ModelContainer(for: Schema([EventRecord.self, AppSettings.self]),
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = CountdownStore(container: container, notifications: NotificationScheduler(client: FakeCenter()))
        store.settings.rotateMenuBar = false
        for i in 0..<eventCount {
            store.save(CountdownEvent(title: "Event \(i)", targetDate: .now.addingTimeInterval(Double(i + 1) * 86_400)))
        }
        let hc = NSHostingController(rootView: PopoverView()
            .environment(store).environment(MinuteClock()).environment(Router())
            .environment(LaunchAtLogin()).environment(RotationClock()))
        _ = hc.view
        hc.view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))   // let measured heights settle
        hc.view.layoutSubtreeIfNeeded()
        // The menu-bar window can be sized to the content's *minimum* height,
        // which is where a bare ScrollView collapses to nothing.
        return hc.sizeThatFits(in: .zero).height
    }

    @Test func otherCountdownsAreVisibleAtNaturalSize() throws {
        let one = try minimumHeight(eventCount: 1)
        let three = try minimumHeight(eventCount: 3)
        // Two more rows (plus the "Upcoming" header) must add real height.
        #expect(three - one >= 90, "one: \(one), three: \(three)")
    }

    @Test func manyEventsStayShortAndScroll() throws {
        let many = try minimumHeight(eventCount: 30)
        #expect(many <= 560, "popover is \(many)pt tall with 30 events")
        let three = try minimumHeight(eventCount: 3)
        #expect(many > three)
    }
}
