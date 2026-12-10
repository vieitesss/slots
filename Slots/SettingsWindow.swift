import Foundation

@MainActor
enum SettingsWindow {
    static let id = "settings"
    static let title = "Settings"

    static var open: (() -> Void)?
}
