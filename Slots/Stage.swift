import AppKit
import SlotsKit
import SwiftUI

/// One transparent, borderless, non-activating panel per screen: the window every
/// transient surface is drawn on (ADR 0006).
///
/// The panels host SwiftUI content: capture covers every screen and takes the mouse
/// and keys there, while the Preview draws on the one screen its Shot came from and
/// takes the mouse only while the pointer is over its card. The editor draws on one
/// screen too: it takes the keys, and the mouse only over its sheet. The palette draws on
/// one screen too: it takes the keys, and the mouse only where its stack is. The stage is
/// never ordered out. An idle stage draws nothing,
/// ignores the mouse, and is fully transparent, so neither a click nor a screenshot
/// reaches it.
///
/// One surface owns the stage at a time. Every `present` takes an `Owner`, and only the
/// owner that presented last is obeyed: a replaced surface's `clear` and `takeMouse` do
/// nothing, so a flow that ends late cannot empty the surface that replaced it.
///
/// A copy's pill is drawn here too, but it belongs to no owner: the surface that copied
/// usually goes as the copy lands, so the pill outlives it, takes neither mouse nor keys, and
/// ends by itself.
@MainActor
final class Stage {
    /// The right to draw on the stage, one per flow.
    ///
    /// A surface makes one when its flow starts and hands it to every stage call it
    /// makes. The stage tells a replaced owner through `onEvicted`, so it can end its own
    /// flow instead of leaving it half-running on someone else's stage.
    @MainActor
    final class Owner {
        /// Runs when another owner takes the stage.
        var onEvicted: (@MainActor () -> Void)?
    }

    /// The stage's one rule: one owner at a time, and only the owner that claimed it last
    /// is obeyed. A value with no UI in it, so the rule can be read as a whole.
    struct Ownership<Owner: AnyObject> {
        private var current: Owner?

        /// Gives the stage to `owner` and hands back the owner it replaced, if any.
        /// Claiming again as the same owner replaces nobody.
        mutating func claim(_ owner: Owner) -> Owner? {
            guard current !== owner else { return nil }
            let previous = current
            current = owner
            return previous
        }

        func isCurrent(_ owner: Owner) -> Bool { current === owner }

        /// The owner gives the stage up on its own terms: its later calls are no longer
        /// obeyed, and the next owner evicts nobody.
        mutating func release(_ owner: Owner) {
            guard current === owner else { return }
            current = nil
        }
    }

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
            if offersKeyToSurface(event), keyHandler?(event) == true { return }
            super.sendEvent(event)
        }

        /// A `⌘`-key event is a key equivalent, which AppKit offers to the window before it
        /// reaches `sendEvent`: the Edit menu's Undo and, behind it, a text field's own undo
        /// would otherwise run ahead of the surface's keys. The surface gets the first look, so
        /// `⌘Z` in the Comment is the session's one stack (spec 24, Undo) and the field's undo
        /// never gets it; every key the surface declines goes where it would have gone.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if offersKeyToSurface(event), keyHandler?(event) == true { return true }
            return super.performKeyEquivalent(with: event)
        }

        /// Whether this key is the surface's to answer, or the focused view's: an input method
        /// composing marked text — Japanese, Chinese, Korean, a dead key on a layout with accents —
        /// owns every key until it commits, so `↩` in the Comment closes the composition, not the
        /// panel (spec 24, Palette, keys). Both paths that offer the surface a key ask here.
        private func offersKeyToSurface(_ event: NSEvent) -> Bool {
            guard event.type == .keyDown else { return false }
            let isComposing = (firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false
            return !isComposing
        }
    }

    /// A pill draws over a surface without taking anything from it: the pointer at the
    /// bottom of the screen still reaches the app underneath.
    private final class PassThroughHost: NSHostingView<AnyView> {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    private final class Surface {
        let panel: Panel
        let host: NSHostingView<AnyView>
        /// The copy's pill: a layer of its own, so a surface's `clear` leaves it alone.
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

    /// Which screens the presented surface draws on: capture covers every screen,
    /// and a surface that belongs to one Shot draws on the one screen it came from.
    private enum Scope {
        case everyScreen
        case screen(CGDirectDisplayID)
    }

    private var surfaces: [Surface] = []
    private var content: ((NSScreen) -> AnyView)?
    private var keyHandler: ((NSEvent) -> Bool)?
    private var ownership = Ownership<Owner>()
    private var isPresented = false
    private var scope: Scope = .everyScreen
    /// Whether the presented surface takes the mouse from the app underneath. Only a
    /// surface drawn over the whole screen, like capture, does.
    private var takesMouse = true
    /// The screen the copy's pill is up on, from the copy until the pill is gone.
    private var noticeScreen: CGDirectDisplayID?
    /// The pill's countdown and fade-out; a new copy replaces it.
    private var noticeTask: Task<Void, Never>?
    private var screenObserver: (any NSObjectProtocol)?

    /// How long the pill stays up, fades in and out included.
    private static let noticeLifetime: Duration = .seconds(1.6)
    /// How long the pill takes to come and to go, where Reduce Motion is off.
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

    /// Draws `content` full screen on every display and takes the mouse for `owner`. Keys
    /// are offered to `keyHandler` first; everything it declines goes where it would have
    /// gone.
    func present(
        _ owner: Owner,
        keyHandler: ((NSEvent) -> Bool)?,
        content: @escaping (NSScreen) -> AnyView
    ) {
        draw(owner, keyHandler: keyHandler, content: content, scope: .everyScreen, takesMouse: true)
    }

    /// Draws `content` on one display only, and out of the way: the surface takes the
    /// mouse only where `takeMouse(_:on:owner:)` says the pointer is over it, and it never
    /// takes keys. Every other screen draws nothing.
    func present(_ owner: Owner, on screen: NSScreen, content: @escaping (NSScreen) -> AnyView) {
        present(owner, on: screen, keyHandler: nil, content: content)
    }

    /// Draws `content` on one display for `owner` as a surface that needs the keys: the
    /// editor. It takes the mouse only where `takeMouse(_:on:owner:)` says the pointer is
    /// over its sheet, so every other click reaches the app underneath, while a click on the
    /// sheet makes the panel key again without activating Slots (ADR 0006). Keys are offered
    /// to `keyHandler` first.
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

    /// Takes the stage for `owner` and draws its content. The surface that held it is told
    /// only after the new content is up: its eviction may empty what it still holds, and
    /// that clear belongs to a replaced owner, so it does nothing.
    private func draw(
        _ owner: Owner,
        keyHandler: ((NSEvent) -> Bool)?,
        content: @escaping (NSScreen) -> AnyView,
        scope: Scope,
        takesMouse: Bool
    ) {
        // A surface arriving takes the screen: the pill an earlier copy left goes at once, so it
        // never lands in a capture (spec 24, Copy).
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

    /// Hands the mouse to the presented surface, or back to the app underneath, for `owner`.
    /// A replaced owner's call does nothing.
    func takeMouse(_ takes: Bool, on screen: NSScreen?, owner: Owner) {
        guard ownership.isCurrent(owner) else { return }
        takesMouse = takes
        surface(on: screen)?.panel.ignoresMouseEvents = !takes
    }

    /// Draws one surface's content and puts it in the presented state: visible and in
    /// front, with whatever part of the screen it covers. A surface made while the
    /// stage is presented gets this too, so a screen that arrives mid-capture is live
    /// at once.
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
        // A surface that takes the mouse only over its own content must not become
        // key on that click: a Preview never takes focus.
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

    /// Becomes key without activating Slots, and only while a surface needs keys. A replaced
    /// owner's call does nothing.
    func makeKey(on screen: NSScreen?, owner: Owner) {
        guard ownership.isCurrent(owner) else { return }
        surface(on: screen)?.panel.makeKey()
    }

    /// Empties the stage for its owner: nothing is drawn, the mouse and keys pass through,
    /// and the composited frame no longer holds any part of Slots. A replaced owner's clear
    /// does nothing, and it does not take the stage back from its new owner.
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
            // A pill up is still something to draw, so the panel stays on screen for it.
            updatePanelAlpha(for: surface)
            surface.panel.ignoresMouseEvents = true
            surface.panel.resignKey()
        }
    }

    /// The owner leaves the stage without emptying it, because the next surface draws in the
    /// same turn: the Preview handing its Shot to the editor, and the editor stepping aside
    /// for a Re-capture. A replaced owner's release does nothing.
    func release(_ owner: Owner) {
        ownership.release(owner)
    }

    /// Says how a copy went, on the screen it came from: a pill at the bottom for a moment.
    ///
    /// It is no surface's content on purpose, because the surface that copied usually goes as
    /// the copy lands: the palette closes, the Preview files, the editor leaves. It takes
    /// neither mouse nor keys, a new copy replaces one still up, and it fades where Reduce
    /// Motion is off (spec 24, Copy).
    func showCopyNotice(_ notice: CopyNotice, on screen: NSScreen?) {
        guard let screen else { return }
        // The pill is no surface's content, so it waits for no `present`: the surfaces are made
        // here when a copy lands first, and the one that says the line comes front for it.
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

    /// A panel is on screen for a surface that draws on it, and for the pill while it says its
    /// line there: a pill is something to draw, so an empty stage becomes visible for it alone.
    private func updatePanelAlpha(for surface: Surface) {
        let drawsSurface = isPresented && draws(on: surface)
        let drawsPill = noticeScreen == surface.displayID
        surface.panel.alphaValue = drawsSurface || drawsPill ? 1 : 0
    }

    /// Takes the pill off a surface at once, a fade still in flight included: its layer would
    /// otherwise keep drawing what the view no longer holds.
    private func clearPill(on surface: Surface) {
        surface.pill.layer?.removeAllAnimations()
        surface.pill.rootView = AnyView(EmptyView())
        surface.pill.alphaValue = 0
    }

    /// The pill starts going: it fades out where Reduce Motion is off, and the stage may draw
    /// nothing again once it has.
    private func fadeOutNotice() {
        guard !reduceMotion else { return }
        for surface in surfaces where surface.displayID == noticeScreen {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.noticeFade
                surface.pill.animator().alphaValue = 0
            }
        }
    }

    /// The pill's view goes, and a stage with no surface on it is fully transparent again.
    private func settleNotice() {
        noticeTask = nil
        noticeScreen = nil
        for surface in surfaces {
            clearPill(on: surface)
            updatePanelAlpha(for: surface)
        }
    }

    /// The pill goes with no fade, because a surface is arriving and must not share the screen
    /// with what an earlier copy left.
    private func endNoticeAtOnce() {
        noticeTask?.cancel()
        noticeTask = nil
        noticeScreen = nil
        for surface in surfaces {
            clearPill(on: surface)
            updatePanelAlpha(for: surface)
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
        host.autoresizingMask = [.width, .height]
        host.frame = NSRect(origin: .zero, size: screen.frame.size)
        let pill = PassThroughHost(rootView: AnyView(EmptyView()))
        pill.safeAreaRegions = []
        pill.autoresizingMask = [.width, .height]
        pill.frame = host.frame
        pill.alphaValue = 0
        // Two layers in one window: the surface's content, and the pill that outlives it.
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
