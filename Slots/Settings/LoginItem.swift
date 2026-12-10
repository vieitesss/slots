import Observation
import ServiceManagement

/// `SMAppService.mainApp` holds no state of its own: every read asks macOS, which is
/// what makes the toggle follow a change the user made in System Settings.
@MainActor
@Observable
final class LoginItem {
    private(set) var isOn: Bool
    private(set) var error: String?

    private let service = SMAppService.mainApp

    init() {
        isOn = SMAppService.mainApp.status == .enabled
    }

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
