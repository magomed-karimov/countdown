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
    func fittingHeight(eventCount: Int) throws -> CGFloat {
        _ = NSApplication.shared
        let container = try ModelContainer(for: Schema([EventRecord.self, AppSettings.self]),
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = CountdownStore(container: container, notifications: NotificationScheduler(client: FakeCenter()))
        store.settings.rotateMenuBar = false
        for i in 0..<eventCount {
            store.save(CountdownEvent(title: "Event \(i)", targetDate: .now.addingTimeInterval(Double(i + 1) * 86_400)))
        }
        let host = NSHostingView(rootView: PopoverView()
            .environment(store).environment(MinuteClock()).environment(Router())
            .environment(LaunchAtLogin()).environment(RotationClock()))
        host.layoutSubtreeIfNeeded()
        return host.fittingSize.height
    }

    @Test func otherCountdownsAreVisibleAtNaturalSize() throws {
        let one = try fittingHeight(eventCount: 1)
        let three = try fittingHeight(eventCount: 3)
        // Two more rows (plus the "Upcoming" header) must add real height.
        #expect(three - one >= 90, "one: \(one), three: \(three)")
    }

    @Test func manyEventsStayShortAndScroll() throws {
        let many = try fittingHeight(eventCount: 30)
        #expect(many <= 560, "popover is \(many)pt tall with 30 events")
        let three = try fittingHeight(eventCount: 3)
        #expect(many > three)
    }
}
