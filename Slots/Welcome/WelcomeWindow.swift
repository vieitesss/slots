import AppKit

/// The welcome window: its scene identity, the way AppKit code opens it, and what the card
/// needs to fly into the Menu bar icon when Done collapses it.
@MainActor
enum WelcomeWindow {
    static let id = "welcome"
    static let title = "Welcome to Slots"

    /// Set by `SlotsApp`: only SwiftUI can open a `Window` scene. A launch request that
    /// arrives before the scene has its opener is kept, so the card opens either way.
    private static var opener: (() -> Void)?
    private static var waitsForOpener = false

    static func setOpener(_ open: @escaping () -> Void) {
        opener = open
        guard waitsForOpener else { return }
        waitsForOpener = false
        open()
    }

    /// Opens the card, which is what a launch without the first-launch flag does.
    static func open() {
        guard let opener else {
            waitsForOpener = true
            return
        }
        opener()
    }

    /// The window SwiftUI made for the scene, kept weak: closing the card ends the scene.
    static weak var window: NSWindow?
    /// The Menu bar icon's frame in screen space, when there is one; set by `AppDelegate`,
    /// which owns the status item.
    static var iconFrame: (() -> NSRect?)?

    /// Makes the card's window the card's own: clear, so the glass has the desktop behind
    /// it, with no title bar and draggable by the glass.
    static func adopt(_ window: NSWindow) {
        self.window = window
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = true
    }

    /// Brings the card back in front of System Settings after a grant: the flow leaves
    /// System Settings frontmost, and setup happens in the card.
    static func bringToFront() {
        Activation.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// How far the Menu bar icon is from the card's centre, in the card's own coordinates,
    /// which is the direction Done collapses toward. The screen's y grows up and a view's
    /// grows down, so the height changes sign.
    static func collapseOffset() -> CGSize {
        guard let window, let icon = iconFrame?() else { return .zero }
        let card = window.frame
        return CGSize(
            width: icon.midX - card.midX,
            height: card.midY - icon.midY
        )
    }
}
