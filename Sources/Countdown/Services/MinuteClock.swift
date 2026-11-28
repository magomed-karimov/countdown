import AppKit
import Foundation
import Observation
import CountdownCore

/// Publishes `now`, ticking once per wall-clock minute (aligned to :00).
///
/// Only views that read `now` re-render on a tick, so the rest of the app stays
/// idle. It also ticks immediately after sleep/wake, a clock change or a
/// time-zone change, so the label is never stale.
@MainActor
@Observable
final class MinuteClock {
    private(set) var now: Date = .now
    /// Bumps when the system time zone changes, so views recompute "today".
    private(set) var timeZoneGeneration = 0

    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var observers: [Task<Void, Never>] = []

    init() {
        start()
    }

    func tick() { now = .now }

    private func start() {
        loop = Task { [weak self] in
            while !Task.isCancelled {
                let next = MinuteTicker.nextBoundary(after: .now)
                // Small tolerance lets the system coalesce timers and save energy.
                try? await Task.sleep(until: .now + .seconds(max(0.05, next.timeIntervalSinceNow)),
                                      tolerance: .milliseconds(500), clock: .continuous)
                guard !Task.isCancelled else { return }
                self?.tick()
            }
        }

        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(observe(workspace, NSWorkspace.didWakeNotification))
        observers.append(observe(NotificationCenter.default, .NSSystemClockDidChange))
        observers.append(observe(NotificationCenter.default, .NSSystemTimeZoneDidChange, timeZone: true))
        observers.append(observe(NotificationCenter.default, .NSCalendarDayChanged))
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, timeZone: Bool = false) -> Task<Void, Never> {
        Task { [weak self] in
            for await _ in center.notifications(named: name).map({ _ in () }) {
                if timeZone {
                    NSTimeZone.resetSystemTimeZone()
                    self?.timeZoneGeneration += 1
                }
                self?.tick()
            }
        }
    }

    deinit {
        loop?.cancel()
        observers.forEach { $0.cancel() }
    }
}
