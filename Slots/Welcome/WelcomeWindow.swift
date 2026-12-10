import AppKit

@MainActor
enum WelcomeWindow {
    static let id = "welcome"
    static let title = "Welcome to Slots"

    private static var opener: (() -> Void)?
    private static var waitsForOpener = false

    static func setOpener(_ open: @escaping () -> Void) {
        opener = open
        guard waitsForOpener else { return }
        waitsForOpener = false
        show()
    }

    static func open() {
        guard opener != nil else {
            waitsForOpener = true
            return
        }
        show()
    }

    /// The scene remembers the frame its window last had and puts it back as the card comes
    /// up, which is after the card is placed, so the card keeps no place of its own: it is
    /// centred on every open.
    private static func show() {
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame \(id)")
        needsCentering = true
        opener?()
    }

    static weak var window: NSWindow?
    static var iconFrame: (() -> NSRect?)?
    static var stage: Stage?
    static var onFiling: (() -> Void)?

    private static var needsCentering = true
    private static var centersItself = false
    private static var centeringObservers: [any NSObjectProtocol] = []

    static func adopt(_ window: NSWindow) {
        self.window = window
        window.isOpaque = false
        window.backgroundColor = .clear
        window.styleMask.insert(.fullSizeContentView)
        window.isMovableByWindowBackground = true
        guard needsCentering else { return }
        needsCentering = false
        centerWhenOnScreen(window)
    }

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

    private static func center(_ window: NSWindow) {
        guard centersItself else { return }
        guard let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let card = window.frame
        window.setFrameOrigin(NSPoint(
            x: visible.midX - card.width / 2,
            y: visible.midY - card.height / 2
        ))
    }

    private static func stopCentering() {
        centersItself = false
        for observer in centeringObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        centeringObservers = []
    }

    static func bringToFront() {
        Activation.activate()
        window?.makeKeyAndOrderFront(nil)
    }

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
