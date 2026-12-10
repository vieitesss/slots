import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class GrantFlow {
    enum Permission {
        case screenRecording
        case accessibility

        var pane: SystemSettings.Pane {
            switch self {
            case .screenRecording: .screenRecording
            case .accessibility: .accessibility
            }
        }

        var name: String { pane.name }

        @MainActor
        func isOn(in permissions: Permissions) -> Bool {
            switch self {
            case .screenRecording: permissions.screenRecording
            case .accessibility: permissions.accessibility
            }
        }
    }

    enum State {
        case waiting
        case checking
        case notShowingUp
        case granted
    }

    static let width: CGFloat = 128
    static let height: CGFloat = 148
    private static let topInset: CGFloat = 130
    private static let tick: TimeInterval = 1
    private static let patience: TimeInterval = 5
    private static let grantedDelay: TimeInterval = 1.4
    private static let goneTicks = 2

    private(set) var state: State = .waiting

    private static var current: GrantFlow?

    private let permission: Permission
    private let permissions: Permissions
    private let onGranted: (@MainActor () -> Void)?
    private var panel: Panel?
    private var clock: Timer?
    private var droppedAt: Date?
    private var sawSystemSettings = false
    private var goneTicks = 0

    private init(permission: Permission, permissions: Permissions, onGranted: (@MainActor () -> Void)?) {
        self.permission = permission
        self.permissions = permissions
        self.onGranted = onGranted
        self.state = .waiting
    }

    static func start(_ permission: Permission, onGranted: (@MainActor () -> Void)? = nil) {
        current?.close()
        let flow = GrantFlow(permission: permission, permissions: Permissions.shared, onGranted: onGranted)
        current = flow
        Task { await flow.begin() }
    }

    var title: String {
        switch state {
        case .waiting: "Drag Slots into the list"
        case .checking: "Approve with Touch ID or your password if asked."
        case .notShowingUp: "Select Slots, click −, then drag it in again."
        case .granted: "\(permission.name) is on"
        }
    }

    var subtitle: String? {
        switch state {
        case .waiting: "…or turn it on if it's already there."
        case .checking, .notShowingUp: nil
        case .granted: "You can close System Settings."
        }
    }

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

    func close() {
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

    private func begin() async {
        await permissions.refresh()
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
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false

        let host = HostingView(rootView: AnyView(GrantBar(flow: self)))
        host.safeAreaRegions = []
        panel.contentView = host
        self.panel = panel
        place()
        panel.orderFrontRegardless()
        startClock()
    }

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

    private func startClock() {
        clock?.invalidate()
        let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pulse() }
        }
        // Common modes, so the bar keeps following the window during a drag.
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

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
            place()
            if state == .checking, let droppedAt, Date.now.timeIntervalSince(droppedAt) >= Self.patience {
                state = .notShowingUp
            }
        }
    }

    private func granted() {
        guard state != .granted else { return }
        state = .granted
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
