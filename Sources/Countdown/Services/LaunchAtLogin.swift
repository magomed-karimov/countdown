import Foundation
import Observation
import ServiceManagement

/// Wraps `SMAppService.mainApp`. The system is the source of truth, so the
/// toggle reflects what the user may have changed in System Settings.
@MainActor
@Observable
final class LaunchAtLogin {
    private(set) var isEnabled = false
    private(set) var needsApproval = false
    private(set) var errorMessage: String?

    init() { refresh() }

    func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = status == .enabled
        needsApproval = status == .requiresApproval
    }

    func set(_ enabled: Bool) {
        errorMessage = nil
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            errorMessage = "Couldn’t change the login item: \(error.localizedDescription). Move Countdown to Applications and try again."
        }
        refresh()
        if needsApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}
