import AppKit
import Observation
import SlotsKit
import SwiftUI

@MainActor
@Observable
final class CaptureSession {
    /// Pointer in AppKit's global screen space, where the crosshair draws.
    private(set) var pointer: CGPoint?
    private(set) var dragOrigin: CGPoint?
    private(set) var dragPoint: CGPoint?
    private(set) var dragScreen: NSRect?
    private(set) var isWindowMode = false
    /// The window a click would take, in AppKit's global screen space.
    private(set) var highlightedWindow: NSRect?
    private(set) var isCapturing = false

    var onCaptured: ((Shot.ID, PreviewOrigin) -> Void)?

    private var recapture: (@MainActor (ScreenCapture.Captured?) -> Void)?

    private let store: Store
    private let stage: Stage
    private let permissions: Permissions
    private let owner = Stage.Owner()
    private var highlightedID: CGWindowID?
    private var keyDisplay: CGDirectDisplayID?
    private var isMissingScreenRecording = false
    private var missingDisplay: CGDirectDisplayID?
    private var permissionReads = 0

    private static let clickDistance: CGFloat = 3

    /// One stage, shared with every surface that draws on it (ADR 0006).
    init(store: Store, stage: Stage, permissions: Permissions = .shared) {
        self.store = store
        self.stage = stage
        self.permissions = permissions
        owner.onEvicted = { [weak self] in self?.cancel() }
    }

    func start() {
        guard !isMissingScreenRecording else {
            dismissMissingScreenRecording()
            return
        }
        guard !isCapturing else {
            cancel()
            return
        }
        finishRecapture(nil)
        captureOncePermitted()
    }

    private func captureOncePermitted() {
        guard permissions.screenRecording else {
            permissionReads += 1
            let reading = permissionReads
            Task {
                await permissions.refresh()
                // A trigger, or a surface that took the stage, ended this flow while the
                // reading ran: its answer belongs to nobody (issue #25).
                guard reading == permissionReads else { return }
                guard !isCapturing, !isMissingScreenRecording else { return }
                if permissions.screenRecording {
                    beginCapture()
                } else {
                    presentMissingScreenRecording()
                }
            }
            return
        }

        beginCapture()
    }

    private func dropPermissionRead() {
        permissionReads += 1
    }

    private func beginCapture() {
        isCapturing = true
        pointer = NSEvent.mouseLocation
        stage.present(owner, keyHandler: { [weak self] event in
            self?.handleKey(event) ?? false
        }, content: { [weak self] screen in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(CaptureOverlay(screen: screen, session: self))
        })
        stage.makeKey(on: screen(containing: NSEvent.mouseLocation), owner: owner)
        keyDisplay = screen(containing: NSEvent.mouseLocation)?.displayID
        Cursor.hide()
    }

    func startRecapture(_ result: @escaping @MainActor (ScreenCapture.Captured?) -> Void) {
        recapture = result
        guard !isCapturing, !isMissingScreenRecording else {
            finishRecapture(nil)
            return
        }
        captureOncePermitted()
    }

    private func finishRecapture(_ captured: ScreenCapture.Captured?) {
        let result = recapture
        recapture = nil
        result?(captured)
    }

    func cancel() {
        dropPermissionRead()
        if isMissingScreenRecording {
            dismissMissingScreenRecording()
        }
        end()
        finishRecapture(nil)
    }

    private func presentMissingScreenRecording() {
        let screen = screen(containing: NSEvent.mouseLocation)
        isMissingScreenRecording = true
        missingDisplay = screen?.displayID
        stage.present(owner, keyHandler: { [weak self] event in
            self?.handleMissingKey(event) ?? false
        }, content: { [weak self] contentScreen in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(MissingScreenRecordingPanel(
                session: self,
                screen: contentScreen,
                isCentred: contentScreen.displayID == self.missingDisplay
            ))
        })
        stage.makeKey(on: screen, owner: owner)
    }

    func dismissMissingScreenRecording() {
        guard isMissingScreenRecording else { return }
        isMissingScreenRecording = false
        missingDisplay = nil
        stage.clear(owner)
        finishRecapture(nil)
    }

    func allowScreenRecording() {
        dismissMissingScreenRecording()
        GrantFlow.start(.screenRecording)
    }

    private func handleMissingKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard modifiers.isEmpty else { return false }
        switch event.keyCode {
        case Key.returnKey, Key.enter:
            allowScreenRecording()
            return true
        case Key.escape:
            dismissMissingScreenRecording()
            return true
        default:
            return false
        }
    }

    func pointerMoved(to point: CGPoint) {
        follow(point)
        if dragOrigin != nil {
            dragPoint = point
        }
    }

    func pressed(at point: CGPoint) {
        dragOrigin = point
        dragPoint = point
        dragScreen = screen(containing: point)?.frame
    }

    func dragged(to point: CGPoint) {
        guard dragOrigin != nil else { return }
        // A held button stops `mouseMoved`, so the drag is what moves the `+`
        // and the guides.
        follow(point)
        dragPoint = point
    }

    private func follow(_ point: CGPoint) {
        pointer = point
        if let screen = screen(containing: point), screen.displayID != keyDisplay {
            keyDisplay = screen.displayID
            stage.makeKey(on: screen, owner: owner)
        }
        if isWindowMode {
            highlight(at: point)
        }
    }

    func released(at point: CGPoint) {
        guard let origin = dragOrigin else { return }
        dragPoint = point
        let selection = self.selection
        let isClick = hypot(point.x - origin.x, point.y - origin.y) < Self.clickDistance
        dragOrigin = nil
        dragScreen = nil

        if isClick || isWindowMode {
            capture(windowAt: point)
        } else if let selection {
            capture(origin: selection, on: screen(holding: selection)) {
                try await ScreenCapture.captured(region: selection)
            }
        } else {
            cancel()
        }
    }

    var selection: NSRect? {
        guard let origin = dragOrigin, let point = dragPoint, let bounds = dragScreen else { return nil }
        let rect = NSRect(
            x: min(origin.x, point.x),
            y: min(origin.y, point.y),
            width: abs(point.x - origin.x),
            height: abs(point.y - origin.y)
        ).intersection(bounds)
        return rect.width >= 1 && rect.height >= 1 ? rect : nil
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard modifiers.isEmpty else { return false }
        switch event.keyCode {
        case Key.space:
            isWindowMode.toggle()
            if isWindowMode, let pointer {
                highlight(at: pointer)
            } else {
                highlightedID = nil
                highlightedWindow = nil
            }
            return true
        case Key.f, Key.returnKey, Key.enter:
            captureFullScreen()
            return true
        case Key.escape:
            cancel()
            return true
        default:
            return false
        }
    }

    func captureFullScreen() {
        let point = pointer ?? NSEvent.mouseLocation
        guard let screen = screen(containing: point) else {
            cancel()
            return
        }
        capture(origin: screen.frame, on: screen) {
            try await ScreenCapture.captured(region: screen.frame)
        }
    }

    private func capture(windowAt point: CGPoint) {
        guard let target = ScreenCapture.target(at: ScreenCoordinates.quartz(point)) else {
            cancel()
            return
        }
        capture(origin: target.frame, on: screen(holding: target.frame)) {
            try await ScreenCapture.captured(window: target.window)
        }
    }

    private func capture(
        origin rect: NSRect,
        on screen: NSScreen?,
        take: @escaping () async throws -> ScreenCapture.Captured?
    ) {
        end()
        Task {
            do {
                guard let captured = try await take() else {
                    finishRecapture(nil)
                    return
                }
                if recapture != nil {
                    finishRecapture(captured)
                    return
                }
                let shot = try store.addCapturedShot(
                    png: try captured.png(),
                    pixelSize: captured.pixelSize,
                    scale: captured.scale
                )
                if let screen = screen ?? NSScreen.screens.first {
                    onCaptured?(shot, PreviewOrigin(screen: screen, rect: rect))
                }
            } catch {
                finishRecapture(nil)
                report(error)
            }
        }
    }

    private func end() {
        guard isCapturing else { return }
        isCapturing = false
        stage.clear(owner)
        Cursor.show()
        pointer = nil
        dragOrigin = nil
        dragPoint = nil
        dragScreen = nil
        isWindowMode = false
        highlightedID = nil
        highlightedWindow = nil
        keyDisplay = nil
    }

    private func highlight(at point: CGPoint) {
        let target = ScreenCapture.target(at: ScreenCoordinates.quartz(point))
        guard target?.window != highlightedID else { return }
        highlightedID = target?.window
        highlightedWindow = target?.frame
    }

    private func screen(containing point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) }
    }

    private func screen(holding rect: NSRect) -> NSScreen? {
        screen(containing: CGPoint(x: rect.midX, y: rect.midY))
    }

    private func report(_ error: any Error) {
        FileHandle.standardError.write(Data("Slots could not capture: \(error)\n".utf8))
    }

    private enum Key {
        static let space: UInt16 = 49
        static let f: UInt16 = 3
        static let returnKey: UInt16 = 36
        static let enter: UInt16 = 76
        static let escape: UInt16 = 53
    }
}
