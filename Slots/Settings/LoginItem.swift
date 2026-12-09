import Observation
import ServiceManagement

/// Open at login, as the login item macOS keeps for Slots's bundle identifier.
///
/// `SMAppService.mainApp` holds no state of its own: every read asks macOS, which is
/// what makes the toggle follow a change the user made in System Settings.
@MainActor
@Observable
final class LoginItem {
    /// Whether macOS opens Slots at login.
    private(set) var isOn: Bool
    /// Why the last change failed, shown inline beside the toggle.
    private(set) var error: String?

    private let service = SMAppService.mainApp

    init() {
        isOn = SMAppService.mainApp.status == .enabled
    }

    /// Turns the login item on or off. A failure leaves the toggle where macOS has it
    /// and keeps the reason, so the switch never lies about the state.
    func set(_ on: Bool) {
        error = nil
        do {
            if on {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            self.error = error.localizedDescription
        }
        isOn = SMAppService.mainApp.status == .enabled
    }
}
