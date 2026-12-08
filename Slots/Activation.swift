import AppKit

/// The two times Slots activates: the Settings window and the library alert.
@MainActor
enum Activation {
    /// Brings Slots to the front.
    ///
    /// `NSApp.activate()` alone is cooperative: called from a status menu in an
    /// `LSUIElement` app, the system leaves the previous app frontmost, so the
    /// Settings window or the alert opens behind it and `⌘Q` never reaches Slots.
    static func activate() {
        NSApp.activate(ignoringOtherApps: true)
    }
}
