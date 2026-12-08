import AppKit
import SwiftUI

/// One transparent, borderless, non-activating panel per screen: the window every
/// transient surface is drawn on (ADR 0006).
///
/// The panels host SwiftUI content, so the Preview, the editor, and the palette
/// join the capture surface here later. The stage is never ordered out. An idle
/// stage draws nothing, ignores the mouse, and is fully transparent, so neither a
/// click nor a screenshot reaches it.
@MainActor
final class Stage {
    /// A stage panel takes keys only while its surface asks for them, and it
    /// never activates Slots: making a non-activating panel key is Spotlight's
    /// trick, and it leaves the app in front alone.
    private final class Panel: NSPanel {
        /// Last look at key events, for surfaces that need a key without hosting
        /// a text field.
        var keyHandler: ((NSEvent) -> Bool)?

        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }

        override func sendEvent(_ event: NSEvent) {
            if event.type == .keyDown, keyHandler?(event) == true { return }
            super.sendEvent(event)
        }
    }

    private final class Surface {
        let panel: Panel
        let host: NSHostingView<AnyView>
        var screen: NSScreen

        init(screen: NSScreen, panel: Panel, host: NSHostingView<AnyView>) {
            self.screen = screen
            self.panel = panel
            self.host = host
        }

        var displayID: CGDirectDisplayID { screen.displayID }
    }

    private var surfaces: [Surface] = []
    private var content: ((NSScreen) -> AnyView)?
    private var keyHandler: ((NSEvent) -> Bool)?
    private var isPresented = false
    private var screenObserver: (any NSObjectProtocol)?

    init() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.sync() }
        }
    }

    /// Draws `content` full screen on every display and takes the mouse. Keys are
    /// offered to `keyHandler` first; everything it declines goes where it would
    /// have gone.
    func present(keyHandler: ((NSEvent) -> Bool)?, content: @escaping (NSScreen) -> AnyView) {
        self.keyHandler = keyHandler
        self.content = content
        isPresented = true
        sync()
        for surface in surfaces {
            show(surface)
        }
    }

    /// Draws one surface's content and puts it in the presented state: visible,
    /// taking the mouse, and in front. A surface made while the stage is presented
    /// gets this too, so a screen that arrives mid-capture is live at once.
    private func show(_ surface: Surface) {
        surface.host.rootView = content?(surface.screen) ?? AnyView(EmptyView())
        surface.panel.keyHandler = keyHandler
        surface.panel.alphaValue = 1
        surface.panel.ignoresMouseEvents = false
        surface.panel.orderFrontRegardless()
    }

    /// Becomes key without activating Slots, and only while a surface needs keys.
    func makeKey(on screen: NSScreen?) {
        let surface = screen.flatMap { screen in
            surfaces.first { $0.displayID == screen.displayID }
        } ?? surfaces.first
        surface?.panel.makeKey()
    }

    /// Empties the stage: nothing is drawn, the mouse and keys pass through, and
    /// the composited frame no longer holds any part of Slots.
    func clear() {
        isPresented = false
        for surface in surfaces {
            surface.host.rootView = AnyView(EmptyView())
            surface.panel.keyHandler = nil
            surface.panel.alphaValue = 0
            surface.panel.ignoresMouseEvents = true
            surface.panel.resignKey()
        }
    }

    /// Follows the current displays: a panel is added for each new screen, and the
    /// panel of a screen that went away is closed.
    private func sync() {
        let screens = NSScreen.screens

        for surface in surfaces where !screens.contains(where: { $0.displayID == surface.displayID }) {
            surface.panel.orderOut(nil)
            surface.panel.close()
        }
        surfaces.removeAll { surface in !screens.contains { $0.displayID == surface.displayID } }

        for screen in screens {
            if let surface = surfaces.first(where: { $0.displayID == screen.displayID }) {
                surface.screen = screen
                surface.panel.setFrame(screen.frame, display: false)
            } else {
                surfaces.append(makeSurface(for: screen))
            }
        }
    }

    private func makeSurface(for screen: NSScreen) -> Surface {
        let panel = Panel(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.animationBehavior = .none
        // Over the menu bar and over full-screen apps, and on every Space.
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = true
        // Nothing the stage draws belongs in a screenshot, Slots' own included.
        panel.sharingType = .none
        panel.alphaValue = 0
        panel.keyHandler = keyHandler

        let host = NSHostingView(rootView: AnyView(EmptyView()))
        host.safeAreaRegions = []
        panel.contentView = host
        panel.setFrame(screen.frame, display: false)
        let surface = Surface(screen: screen, panel: panel, host: host)
        if isPresented {
            show(surface)
        }
        return surface
    }
}
