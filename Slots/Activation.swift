import AppKit

@MainActor
enum Activation {
    /// `NSApp.activate()` alone is cooperative: called from a status menu in an
    /// `LSUIElement` app, the system leaves the previous app frontmost, so the
    /// Settings window or the alert opens behind it and `⌘Q` never reaches Slots.
    static func activate() {
        NSApp.activate(ignoringOtherApps: true)
    }
}
