import AppKit
import Foundation
import Observation
import CountdownCore

/// Drives menu-bar rotation. Publishes `slotDate` at each rotation boundary,
/// and pauses (no wake-ups) while rotation wouldn't help: popover open, screen
/// asleep, VoiceOver running, rotation off, or fewer than two events.
@MainActor
@Observable
final class RotationClock {
    /// The moment used to pick which event the menu bar shows. Only changes on a
    /// rotation boundary, so views reading it redraw every N seconds at most.
    private(set) var slotDate: Date = .now

    var popoverOpen = false { didSet { if popoverOpen != oldValue { wake() } } }
    private var screenAsleep = false { didSet { wake() } }
    private var voiceOverOn = NSWorkspace.shared.isVoiceOverEnabled { didSet { wake() } }

    @ObservationIgnored private weak var store: CountdownStore?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var observers: [Task<Void, Never>] = []
    @ObservationIgnored private var voiceOverObservation: NSKeyValueObservation?
    @ObservationIgnored private var pending: CheckedContinuation<Void, Never>?

    init() {}

    func attach(to store: CountdownStore) {
        self.store = store
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(watch(ws, NSWorkspace.screensDidSleepNotification) { $0.screenAsleep = true })
        observers.append(watch(ws, NSWorkspace.willSleepNotification) { $0.screenAsleep = true })
        observers.append(watch(ws, NSWorkspace.sessionDidResignActiveNotification) { $0.screenAsleep = true })
        observers.append(watch(ws, NSWorkspace.screensDidWakeNotification) { $0.screenAsleep = false })
        observers.append(watch(ws, NSWorkspace.didWakeNotification) { $0.screenAsleep = false })
        observers.append(watch(ws, NSWorkspace.sessionDidBecomeActiveNotification) { $0.screenAsleep = false })
        voiceOverObservation = NSWorkspace.shared.observe(\.isVoiceOverEnabled) { [weak self] ws, _ in
            let on = ws.isVoiceOverEnabled
            Task { @MainActor in self?.voiceOverOn = on }
        }
        start()
    }

    /// Call after settings or events change, so a paused clock re-evaluates.
    func wake() {
        pending?.resume()
        pending = nil
    }

    private var interval: Double? {
        guard let s = store?.settings, s.rotateMenuBar else { return nil }
        return MenuBarRotation.clampedInterval(Double(s.rotationSeconds))
    }

    private var shouldRotate: Bool {
        guard let store else { return false }
        return MenuBarRotation.shouldRotate(
            enabled: store.settings.rotateMenuBar && store.settings.showCountdownInMenuBar,
            candidateCount: MenuBarRotation.candidates(from: store.events, now: .now).count,
            popoverOpen: popoverOpen, screenAsleep: screenAsleep, voiceOverOn: voiceOverOn)
    }

    private func start() {
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if self.shouldRotate, let interval = self.interval {
                    let next = MenuBarRotation.nextChange(after: .now, interval: interval)
                    try? await Task.sleep(until: .now + .seconds(max(0.05, next.timeIntervalSinceNow)),
                                          tolerance: .seconds(1), clock: .continuous)
                    if self.shouldRotate { self.slotDate = .now }
                } else {
                    // Paused: wait for a state change, re-checking now and then for new events.
                    await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                        self.pending = c
                        Task { @MainActor [weak self] in
                            try? await Task.sleep(for: .seconds(30))
                            self?.wake()
                        }
                    }
                }
            }
        }
    }

    private func watch(_ center: NotificationCenter, _ name: Notification.Name,
                       _ apply: @escaping @MainActor (RotationClock) -> Void) -> Task<Void, Never> {
        Task { [weak self] in
            for await _ in center.notifications(named: name).map({ _ in () }) {
                guard let self else { return }
                apply(self)
            }
        }
    }

    deinit {
        loop?.cancel()
        observers.forEach { $0.cancel() }
    }
}
