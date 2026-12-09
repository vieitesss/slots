import AppKit
import Observation
import SwiftUI

/// The drag-to-grant flow: a narrow bar that sits beside System Settings' window,
/// carrying the app icon the user drags into the privacy list, and watching the
/// permission come on.
///
/// The flow opens the pane itself, so every Allow… in Slots is the same call:
/// `GrantFlow.start(.screenRecording)`. It never asks for the permission, because
/// Screen Recording has no request call that survives a rebuild: the grant is the
/// drag.
@MainActor
@Observable
final class GrantFlow {
    /// The permission the bar is waiting on. One bar serves both.
    enum Permission {
        case screenRecording
        case accessibility

        var pane: SystemSettings.Pane {
            switch self {
            case .screenRecording: .screenRecording
            case .accessibility: .accessibility
            }
        }

        /// The permission's name in Slots' copy: "Screen Recording is on".
        var name: String { pane.name }

        @MainActor
        func isOn(in permissions: Permissions) -> Bool {
            switch self {
            case .screenRecording: permissions.screenRecording
            case .accessibility: permissions.accessibility
            }
        }
    }

    /// What the bar says. A drop moves it from `waiting` to `checking`, and five
    /// seconds of a permission still off move it to `notShowingUp`.
    enum State {
        case waiting
        case checking
        case notShowingUp
        case granted
    }

    /// The bar's width, fixed by the spec, and the height its copy needs. One height for
    /// every state, so a state change does not resize the panel under the pointer.
    static let width: CGFloat = 128
    static let height: CGFloat = 148
    /// How far below System Settings' window top the bar hangs, and how far beside it.
    private static let topInset: CGFloat = 130
    /// How often the bar reads the permission, and follows System Settings' window.
    private static let tick: TimeInterval = 1
    /// How long a drop may take before the bar stops saying Checking….
    private static let patience: TimeInterval = 5
    /// How long "…is on" stays before the bar goes away.
    private static let grantedDelay: TimeInterval = 1.4
    /// How many ticks System Settings may be gone before the bar goes with it.
    private static let goneTicks = 2

    private(set) var state: State = .waiting

    /// The one bar on screen. Starting another closes it: a bar serves one permission
    /// at a time, and two would fight over the same place.
    private static var current: GrantFlow?

    private let permission: Permission
    private let permissions: Permissions
    private let onGranted: (@MainActor () -> Void)?
    private var panel: Panel?
    private var clock: Timer?
    /// When the user dropped the icon, which is what the five seconds count from.
    private var droppedAt: Date?
    /// Whether System Settings has been seen running since the bar appeared, and for
    /// how many ticks it has been gone. The bar outlives a quit-and-reopen, not a quit.
    private var sawSystemSettings = false
    private var goneTicks = 0

    private init(permission: Permission, permissions: Permissions, onGranted: (@MainActor () -> Void)?) {
        self.permission = permission
        self.permissions = permissions
        self.onGranted = onGranted
        self.state = .waiting
    }

    /// Shows the grant bar for `permission`, opening its System Settings pane.
    ///
    /// `onGranted` runs once the permission is on, before the bar closes, so a welcome
    /// card can come back in front of System Settings. A permission that is already on
    /// shows no bar: the callback runs by itself.
    static func start(_ permission: Permission, onGranted: (@MainActor () -> Void)? = nil) {
        current?.close()
        let flow = GrantFlow(permission: permission, permissions: Permissions.shared, onGranted: onGranted)
        current = flow
        Task { await flow.begin() }
    }

    // MARK: - States

    /// The headline the bar shows for its state.
    var title: String {
        switch state {
        case .waiting: "Drag Slots into the list"
        case .checking: "Approve with Touch ID or your password if asked."
        case .notShowingUp: "Select Slots, click −, then drag it in again."
        case .granted: "\(permission.name) is on"
        }
    }

    /// The line under it, when the state has one.
    var subtitle: String? {
        switch state {
        case .waiting: "…or turn it on if it's already there."
        case .checking, .notShowingUp: nil
        case .granted: "You can close System Settings."
        }
    }

    /// The icon being dragged: the app itself, which is what the privacy list wants.
    var dragItem: NSItemProvider {
        NSItemProvider(contentsOf: Bundle.main.bundleURL) ?? NSItemProvider()
    }

    /// The user started dragging the icon. The drop lands in System Settings, whose
    /// list reads the item; Slots cannot see where it landed, so the drag itself is
    /// what starts checking.
    func dragged() {
        guard state != .granted else { return }
        state = .checking
        droppedAt = .now
    }

    /// The `×`, and the end of a granted bar.
    func close() {
        // Nothing the bar set in motion may reopen System Settings after it is gone.
        SystemSettings.cancelBringForward()
        clock?.invalidate()
        clock = nil
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        droppedAt = nil
        sawSystemSettings = false
        goneTicks = 0
        state = .waiting
        if Self.current === self {
            Self.current = nil
        }
    }

    // MARK: - Showing

    /// Reads the permission once before drawing anything, so an Allow… that the user
    /// had already satisfied never flashes a bar.
    private func begin() async {
        await permissions.refresh()
        // A second Allow… may have replaced this flow while the reading ran.
        guard Self.current === self else { return }
        guard !permission.isOn(in: permissions) else {
            onGranted?()
            close()
            return
        }
        present()
    }

    private func present() {
        SystemSettings.open(permission.pane)

        let panel = Panel(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: Self.height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.animationBehavior = .none
        // Above System Settings, whose window the bar sits beside.
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        // The bar belongs to Slots, so it stays out of screenshots like the stage is.
        panel.sharingType = .none

        let host = HostingView(rootView: AnyView(GrantBar(flow: self)))
        host.safeAreaRegions = []
        panel.contentView = host
        self.panel = panel
        place()
        panel.orderFrontRegardless()
        startClock()
    }

    /// Puts the bar beside System Settings' window: at its right edge, 130 pt below its
    /// top, or at its left edge when the right has no room. With no window to sit
    /// beside, the bar takes the pointer screen's right edge at the same height.
    private func place() {
        guard let panel else { return }
        let anchor = SystemSettings.windowFrame()
        guard let screen = screen(beside: anchor) else { return }
        let size = CGSize(width: Self.width, height: Self.height)
        let visible = screen.visibleFrame
        var origin: CGPoint
        if let anchor {
            let top = anchor.maxY - Self.topInset
            let right = anchor.maxX
            let left = anchor.minX - size.width
            if right + size.width <= visible.maxX {
                origin = CGPoint(x: right, y: top - size.height)
            } else if left >= visible.minX {
                origin = CGPoint(x: left, y: top - size.height)
            } else {
                origin = CGPoint(x: right, y: top - size.height)
            }
        } else {
            origin = CGPoint(x: visible.maxX - size.width, y: visible.maxY - Self.topInset - size.height)
        }
        // Whatever the window did, the bar stays on the screen.
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)
        panel.setFrame(NSRect(origin: origin, size: size), display: false)
    }

    private func screen(beside anchor: NSRect?) -> NSScreen? {
        if let anchor, let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchor) }) {
            return screen
        }
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
    }

    // MARK: - Watching

    private func startClock() {
        clock?.invalidate()
        let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in
            // The run loop runs this on the main thread, which is where a tick belongs.
            MainActor.assumeIsolated { self?.pulse() }
        }
        // Common modes, so the bar keeps following the window during a drag.
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    /// Once a second: read the permission, keep the bar beside the window, and let a
    /// drop that the list ignored turn orange.
    private func pulse() {
        Task {
            await permissions.refresh()
            guard panel != nil else { return }
            if permission.isOn(in: permissions) {
                granted()
                return
            }
            if SystemSettings.isRunning {
                sawSystemSettings = true
                goneTicks = 0
            } else if sawSystemSettings {
                // Two ticks, not one: without Accessibility the flow quits and reopens
                // System Settings, and that ~400 ms gap must not close the bar.
                goneTicks += 1
                if goneTicks >= Self.goneTicks {
                    close()
                    return
                }
            }
            // With no window to sit beside, the bar waits at the screen edge: a
            // minimised System Settings is still the app the user is granting to.
            place()
            if state == .checking, let droppedAt, Date.now.timeIntervalSince(droppedAt) >= Self.patience {
                state = .notShowingUp
            }
        }
    }

    private func granted() {
        guard state != .granted else { return }
        state = .granted
        // The permission is on, so no reopen is owed any more: the user may quit System
        // Settings whenever they like.
        SystemSettings.cancelBringForward()
        clock?.invalidate()
        clock = nil
        onGranted?()
        Task {
            try? await Task.sleep(for: .seconds(Self.grantedDelay))
            guard state == .granted else { return }
            close()
        }
    }

    /// The bar's own panel. It never takes keys: it holds one drag and one click.
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    /// A bar that is not in front still takes the first click: Slots is behind System
    /// Settings the whole time the bar is up.
    private final class HostingView: NSHostingView<AnyView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}
