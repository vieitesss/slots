import Foundation

/// The one Settings window: its scene identity, and the way AppKit code opens it.
@MainActor
enum SettingsWindow {
    static let id = "settings"
    static let title = "Settings"

    /// Set by `SlotsApp`: only SwiftUI can open a `Window` scene.
    static var open: (() -> Void)?
}
