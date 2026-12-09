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
        show()
    }

    /// Opens the card, which is what a launch without the first-launch flag does.
    static func open() {
        guard opener != nil else {
            waitsForOpener = true
            return
        }
        show()
    }

    /// Opens the scene, with the place the card takes on this open.
    ///
    /// The scene remembers the frame its window last had and puts it back as the card comes
    /// up, which is after the card is placed, so the card keeps no place of its own: it is
    /// centred on every open (spec 24, First launch; story 132).
    private static func show() {
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame \(id)")
        needsCentering = true
        opener?()
    }

    /// The window SwiftUI made for the scene, kept weak: closing the card ends the scene.
    static weak var window: NSWindow?
    /// The Menu bar icon's frame in screen space, when there is one; set by `AppDelegate`,
    /// which owns the status item.
    static var iconFrame: (() -> NSRect?)?
    /// The Stage the card's flight is drawn on, which is the one a filed Shot flies on:
    /// set by `AppDelegate` beside `iconFrame`.
    static var stage: Stage?
    /// Runs when Done starts the flight, so the Menu bar icon holds its tray glyph while
    /// the card lands, as it does for a filed Shot.
    static var onFiling: (() -> Void)?

    /// Whether this open still has to be placed. The card is centred once per open, so a
    /// drag by the glass is kept instead of being undone by the next layout.
    private static var needsCentering = true
    /// Whether the card still takes its centre, and the watch on its moves while it does.
    private static var centersItself = false
    private static var centeringObservers: [any NSObjectProtocol] = []

    /// Makes the card's window the card's own: clear, so the glass has the desktop behind
    /// it, with no title bar and draggable by the glass.
    static func adopt(_ window: NSWindow) {
        self.window = window
        window.isOpaque = false
        window.backgroundColor = .clear
        // The card is the window, title bar included: the glass runs up under the traffic
        // lights, so no clear band is left above it for a click to fall through.
        window.styleMask.insert(.fullSizeContentView)
        window.isMovableByWindowBackground = true
        // `adopt` reports again on every layout, so the card is placed on the first one
        // only: a card the user dragged stays where it was put.
        guard needsCentering else { return }
        needsCentering = false
        centerWhenOnScreen(window)
    }

    /// Centres the card on screen, once per open (spec 24, First launch; story 132).
    ///
    /// The scene makes the window and AppKit places it — the restored frame, then its own
    /// idea of a new window — and it can do either after the card is already up, so the
    /// centre is taken again on every move until the glass is dragged. A drag is the user's:
    /// from then on the card stays where they put it.
    private static func centerWhenOnScreen(_ window: NSWindow) {
        stopCentering()
        centersItself = true
        // `willMove` is the user dragging the window: a move Slots makes itself does not post
        // it, so it is the one signal that ends the centring.
        centeringObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.willMoveNotification,
            object: window,
            queue: .main
        ) { _ in
            Task { @MainActor in stopCentering() }
        })
        centeringObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: window,
            queue: .main
        ) { _ in
            Task { @MainActor in center(window) }
        })
        center(window)
    }

    /// Centres the card's content on the screen.
    private static func center(_ window: NSWindow) {
        guard centersItself else { return }
        guard let screen = window.screen ?? NSScreen.main else { return }
        // The glass fills the window, so the frame is the card and the card is what is
        // centred.
        let visible = screen.visibleFrame
        let card = window.frame
        window.setFrameOrigin(NSPoint(
            x: visible.midX - card.width / 2,
            y: visible.midY - card.height / 2
        ))
    }

    /// Stops keeping the card centred: the window has been taken by the user, or is going.
    private static func stopCentering() {
        centersItself = false
        for observer in centeringObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        centeringObservers = []
    }

    /// Brings the card back in front of System Settings after a grant: the flow leaves
    /// System Settings frontmost, and setup happens in the card.
    static func bringToFront() {
        Activation.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// Done ends the card: it flies into the Menu bar icon when there is one to land in,
    /// and closes when there is not (stories 138–139).
    static func finish() {
        guard let window else { return }
        stopCentering()
        guard let icon = iconFrame?() else {
            window.close()
            return
        }
        onFiling?()
        WelcomeCollapse.fly(window, into: icon, on: stage)
    }
}
