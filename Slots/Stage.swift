import AppKit
import SlotsKit
import SwiftUI

@MainActor
final class Stage {
    /// The stage's window level. A window that must draw over the stage names its level from here.
    static let level: NSWindow.Level = .screenSaver

    @MainActor
    final class Owner {
        var onEvicted: (@MainActor () -> Void)?
    }

    struct Ownership {
        private var current: Owner?

        mutating func claim(_ owner: Owner) -> Owner? {
            guard current !== owner else { return nil }
            let previous = current
            current = owner
            return previous
        }

        func isCurrent(_ owner: Owner) -> Bool { current === owner }

        mutating func release(_ owner: Owner) {
            guard current === owner else { return }
            current = nil
        }
    }

    /// A stage panel takes keys only while its surface asks for them, and it
    /// never activates Slots: making a non-activating panel key is Spotlight's
    /// trick, and it leaves the app in front alone.
    private final class Panel: NSPanel {
        var keyHandler: ((NSEvent) -> Bool)?

        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }

        override func sendEvent(_ event: NSEvent) {
            if offersKeyToSurface(event), keyHandler?(event) == true { return }
            super.sendEvent(event)
        }

        /// A `⌘`-key event is a key equivalent, which AppKit offers to the window before it
        /// reaches `sendEvent`: the Edit menu's Undo and, behind it, a text field's own undo
        /// would otherwise run ahead of the surface's keys. The surface gets the first look, so
        /// every key the surface declines goes where it would have gone.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if offersKeyToSurface(event), keyHandler?(event) == true { return true }
            return super.performKeyEquivalent(with: event)
        }

        /// An input method composing marked text owns every key until it commits, so `↩` in the
        /// Comment closes the composition, not the panel.
        private func offersKeyToSurface(_ event: NSEvent) -> Bool {
            guard event.type == .keyDown else { return false }
            let isComposing = (firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false
            return !isComposing
        }
    }

    private final class PassThroughHost: NSHostingView<AnyView> {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    private final class Surface {
        let panel: Panel
        let host: NSHostingView<AnyView>
        let pill: PassThroughHost
        var screen: NSScreen

        init(screen: NSScreen, panel: Panel, host: NSHostingView<AnyView>, pill: PassThroughHost) {
            self.screen = screen
            self.panel = panel
            self.host = host
            self.pill = pill
        }

        var displayID: CGDirectDisplayID { screen.displayID }
    }

    private enum Scope {
        case everyScreen
        case screen(CGDirectDisplayID)
    }

    private var surfaces: [Surface] = []
    private var content: ((NSScreen) -> AnyView)?
    private var keyHandler: ((NSEvent) -> Bool)?
    private var ownership = Ownership()
    private var isPresented = false
    private var scope: Scope = .everyScreen
    private var takesMouse = true
    private var noticeScreen: CGDirectDisplayID?
    private var noticeTask: Task<Void, Never>?
    private var screenObserver: (any NSObjectProtocol)?

    private static let noticeLifetime: Duration = .seconds(1.6)
    private static let noticeFade: TimeInterval = 0.15

    init() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.sync() }
        }
    }

    func present(
        _ owner: Owner,
        keyHandler: ((NSEvent) -> Bool)?,
        content: @escaping (NSScreen) -> AnyView
    ) {
        draw(owner, keyHandler: keyHandler, content: content, scope: .everyScreen, takesMouse: true)
    }

    func present(_ owner: Owner, on screen: NSScreen, content: @escaping (NSScreen) -> AnyView) {
        present(owner, on: screen, keyHandler: nil, content: content)
    }

    /// Draws `content` on one display for `owner` as a surface that needs the keys: a click
    /// on the sheet makes the panel key again without activating Slots (ADR 0006).
    func present(
        _ owner: Owner,
        on screen: NSScreen,
        keyHandler: ((NSEvent) -> Bool)?,
        content: @escaping (NSScreen) -> AnyView
    ) {
        draw(
            owner,
            keyHandler: keyHandler,
            content: content,
            scope: .screen(screen.displayID),
            takesMouse: false
        )
    }

    private func draw(
        _ owner: Owner,
        keyHandler: ((NSEvent) -> Bool)?,
        content: @escaping (NSScreen) -> AnyView,
        scope: Scope,
        takesMouse: Bool
    ) {
        endNoticeAtOnce()
        let replaced = ownership.claim(owner)
        self.keyHandler = keyHandler
        self.content = content
        self.scope = scope
        self.takesMouse = takesMouse
        isPresented = true
        sync()
        for surface in surfaces {
            show(surface)
        }
        replaced?.onEvicted?()
    }

    func takeMouse(_ takes: Bool, on screen: NSScreen?, owner: Owner) {
        guard ownership.isCurrent(owner) else { return }
        takesMouse = takes
        surface(on: screen)?.panel.ignoresMouseEvents = !takes
    }

    private func show(_ surface: Surface) {
        guard draws(on: surface) else {
            surface.host.rootView = AnyView(EmptyView())
            surface.panel.keyHandler = nil
            updatePanelAlpha(for: surface)
            surface.panel.ignoresMouseEvents = true
            return
        }
        surface.host.rootView = content?(surface.screen) ?? AnyView(EmptyView())
        surface.panel.keyHandler = keyHandler
        surface.panel.becomesKeyOnlyIfNeeded = !takesMouse
        updatePanelAlpha(for: surface)
        surface.panel.ignoresMouseEvents = !takesMouse
        surface.panel.orderFrontRegardless()
    }

    private func draws(on surface: Surface) -> Bool {
        switch scope {
        case .everyScreen: true
        case .screen(let display): surface.displayID == display
        }
    }

    private func surface(on screen: NSScreen?) -> Surface? {
        screen.flatMap { screen in
            surfaces.first { $0.displayID == screen.displayID }
        } ?? surfaces.first
    }

    func makeKey(on screen: NSScreen?, owner: Owner) {
        guard ownership.isCurrent(owner) else { return }
        surface(on: screen)?.panel.makeKey()
    }

    func clear(_ owner: Owner) {
        guard ownership.isCurrent(owner) else { return }
        ownership.release(owner)
        isPresented = false
        scope = .everyScreen
        takesMouse = true
        for surface in surfaces {
            surface.host.rootView = AnyView(EmptyView())
            surface.panel.keyHandler = nil
            surface.panel.becomesKeyOnlyIfNeeded = false
            updatePanelAlpha(for: surface)
            surface.panel.ignoresMouseEvents = true
            surface.panel.resignKey()
        }
    }

    func release(_ owner: Owner) {
        ownership.release(owner)
    }

    func showCopyNotice(_ notice: CopyNotice, on screen: NSScreen?) {
        guard let screen else { return }
        sync()
        noticeTask?.cancel()
        noticeScreen = screen.displayID
        for surface in surfaces {
            guard surface.displayID == screen.displayID else {
                clearPill(on: surface)
                updatePanelAlpha(for: surface)
                continue
            }
            surface.pill.rootView = AnyView(CopyPill(notice: notice))
            updatePanelAlpha(for: surface)
            surface.panel.orderFrontRegardless()
            if reduceMotion {
                surface.pill.alphaValue = 1
            } else {
                surface.pill.alphaValue = 0
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = Self.noticeFade
                    surface.pill.animator().alphaValue = 1
                }
            }
        }
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: Self.noticeLifetime)
            guard !Task.isCancelled, let self else { return }
            self.fadeOutNotice()
            if !self.reduceMotion {
                try? await Task.sleep(for: .seconds(Self.noticeFade))
                guard !Task.isCancelled else { return }
            }
            self.settleNotice()
        }
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func updatePanelAlpha(for surface: Surface) {
        let drawsSurface = isPresented && draws(on: surface)
        let drawsPill = noticeScreen == surface.displayID
        surface.panel.alphaValue = drawsSurface || drawsPill ? 1 : 0
    }

    private func clearPill(on surface: Surface) {
        surface.pill.layer?.removeAllAnimations()
        surface.pill.rootView = AnyView(EmptyView())
        surface.pill.alphaValue = 0
    }

    private func fadeOutNotice() {
        guard !reduceMotion else { return }
        for surface in surfaces where surface.displayID == noticeScreen {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.noticeFade
                surface.pill.animator().alphaValue = 0
            }
        }
    }

    private func settleNotice() {
        noticeTask = nil
        noticeScreen = nil
        for surface in surfaces {
            clearPill(on: surface)
            updatePanelAlpha(for: surface)
        }
    }

    private func endNoticeAtOnce() {
        noticeTask?.cancel()
        noticeTask = nil
        noticeScreen = nil
        for surface in surfaces {
            clearPill(on: surface)
            updatePanelAlpha(for: surface)
        }
    }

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
        panel.level = Self.level
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0
        panel.keyHandler = keyHandler

        let host = NSHostingView(rootView: AnyView(EmptyView()))
        host.safeAreaRegions = []
        host.autoresizingMask = [.width, .height]
        host.frame = NSRect(origin: .zero, size: screen.frame.size)
        let pill = PassThroughHost(rootView: AnyView(EmptyView()))
        pill.safeAreaRegions = []
        pill.autoresizingMask = [.width, .height]
        pill.frame = host.frame
        pill.alphaValue = 0
        let container = NSView(frame: host.frame)
        container.addSubview(host)
        container.addSubview(pill)
        panel.contentView = container
        panel.setFrame(screen.frame, display: false)
        let surface = Surface(screen: screen, panel: panel, host: host, pill: pill)
        if isPresented {
            show(surface)
        }
        return surface
    }
}
