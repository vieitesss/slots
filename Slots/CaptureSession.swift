import AppKit
import Observation
import SlotsKit
import SwiftUI

/// The capture surface: where the pointer is, what the drag has selected, and the
/// one way out of a capture.
///
/// One session drives the overlay on every screen, so a pointer that crosses
/// displays keeps one crosshair and one selection.
@MainActor
@Observable
final class CaptureSession {
    /// Pointer in AppKit's global screen space, where the crosshair draws.
    private(set) var pointer: CGPoint?
    private(set) var dragOrigin: CGPoint?
    private(set) var dragPoint: CGPoint?
    /// The screen the drag started on: a region capture stays on one display.
    private(set) var dragScreen: NSRect?
    private(set) var isWindowMode = false
    /// The window a click would take, in AppKit's global screen space.
    private(set) var highlightedWindow: NSRect?
    private(set) var isCapturing = false

    /// Runs when a capture has been written to the Store, with where it came from, so
    /// the Preview can show it on that screen.
    var onCaptured: ((Shot.ID, PreviewOrigin) -> Void)?

    /// Re-capture's result, while that flow runs: the image goes back to the editor
    /// instead of being filed as a new Shot.
    private var recapture: (@MainActor (ScreenCapture.Captured?) -> Void)?

    private let store: Store
    private let stage: Stage
    private let permissions: Permissions
    /// The session's claim on the stage, for as long as a flow holds it. Another surface
    /// taking the stage ends the flow the way a cancel does.
    private let owner = Stage.Owner()
    private var highlightedID: CGWindowID?
    private var keyDisplay: CGDirectDisplayID?
    /// Whether the stage is showing the missing-Screen-Recording panel, and the
    /// display it is centred on.
    private var isMissingScreenRecording = false
    private var missingDisplay: CGDirectDisplayID?
    /// Which permission reading still matters: one that returns after its flow ended is
    /// dropped instead of drawing over the surface that replaced it.
    private var permissionReads = 0

    /// A press that moves less than this is a click, and a click takes a window.
    private static let clickDistance: CGFloat = 3

    /// One stage, shared with every surface that draws on it (ADR 0006).
    init(store: Store, stage: Stage, permissions: Permissions = .shared) {
        self.store = store
        self.stage = stage
        self.permissions = permissions
        owner.onEvicted = { [weak self] in self?.cancel() }
    }

    /// The Capture item, and later the Capture Hotkey: a trigger during a capture
    /// cancels it, so the trigger behaves like a toggle. Without Screen Recording it
    /// is the panel that says why, and a trigger closes it the same way.
    func start() {
        guard !isMissingScreenRecording else {
            dismissMissingScreenRecording()
            return
        }
        guard !isCapturing else {
            cancel()
            return
        }
        // A normal trigger is not a Re-capture: an answer still pending from one is dropped
        // here, so this capture files a Shot rather than being handed to an editor that may
        // already be gone (spec 24, Re-capture).
        finishRecapture(nil)
        captureOncePermitted()
    }

    /// Starts the capture, reading the permission again first when the last reading said no.
    private func captureOncePermitted() {
        guard permissions.screenRecording else {
            // The reading is a moment old at worst, but a permission granted since it
            // was taken must not be refused: read it again before saying no.
            permissionReads += 1
            let reading = permissionReads
            Task {
                await permissions.refresh()
                // A trigger, or a surface that took the stage, ended this flow while the
                // reading ran: its answer belongs to nobody (issue #25).
                guard reading == permissionReads else { return }
                // A capture, or the panel, may have started while the reading ran.
                guard !isCapturing, !isMissingScreenRecording else { return }
                if permissions.screenRecording {
                    // Granted in System Settings since the last reading: this trigger is
                    // the one the user meant to capture with, so capture.
                    beginCapture()
                } else {
                    presentMissingScreenRecording()
                }
            }
            return
        }

        beginCapture()
    }

    /// A permission reading still in flight belongs to a flow that is over: it must not
    /// present over the surface that replaced it.
    private func dropPermissionRead() {
        permissionReads += 1
    }

    /// Draws the capture surface and takes the pointer, keys, and cursor for it.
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

    /// A capture for a saved Shot's Re-capture: the normal overlay, in the screen's space,
    /// with the image handed back instead of filed, and no Preview (spec 24, Re-capture).
    /// Esc, a cancelled drag, or a trigger that closes the flow reports `nil`.
    func startRecapture(_ result: @escaping @MainActor (ScreenCapture.Captured?) -> Void) {
        recapture = result
        guard !isCapturing, !isMissingScreenRecording else {
            // Nothing can capture now, and the editor is already hidden: it hears at once.
            finishRecapture(nil)
            return
        }
        captureOncePermitted()
    }

    /// Hands Re-capture's answer back, once: whatever ends the flow, the editor hears about it.
    private func finishRecapture(_ captured: ScreenCapture.Captured?) {
        let result = recapture
        recapture = nil
        result?(captured)
    }

    /// Esc, a second trigger while capturing, and any owner that needs the stage: the whole
    /// flow ends the way a cancel does, including a permission reading still in flight and
    /// the missing-Screen-Recording panel.
    func cancel() {
        dropPermissionRead()
        if isMissingScreenRecording {
            dismissMissingScreenRecording()
        }
        end()
        finishRecapture(nil)
    }

    // MARK: - Missing Screen Recording

    /// Capture without Screen Recording: a panel that says why, on the pointer's
    /// screen. The palette, browsing, and copying are untouched, which is what "your
    /// saved Shots still work" means.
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

    /// Not now, a click outside the panel, `Esc`, and a second trigger: the panel goes
    /// and nothing is captured.
    func dismissMissingScreenRecording() {
        guard isMissingScreenRecording else { return }
        isMissingScreenRecording = false
        missingDisplay = nil
        stage.clear(owner)
        // A Re-capture that stops at the panel took nothing either.
        finishRecapture(nil)
    }

    /// Allow…, and `↩`: the drag-to-grant bar takes over, and the user grants Screen
    /// Recording by dragging Slots into the list.
    func allowScreenRecording() {
        dismissMissingScreenRecording()
        GrantFlow.start(.screenRecording)
    }

    /// `↩` and `Esc` are the whole keyboard for the panel; the modifiers belong to the
    /// system.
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

    // MARK: - Pointer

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

    /// Everything that follows the pointer: the crosshair and the guides, the key
    /// stage, and the window highlight.
    private func follow(_ point: CGPoint) {
        pointer = point
        if let screen = screen(containing: point), screen.displayID != keyDisplay {
            // Keys follow the pointer: a stage on another display is not key yet.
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

        // A click takes the window under the pointer, and window mode takes it
        // however far the pointer travelled.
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

    /// The region the drag has selected, clamped to the screen it started on.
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

    // MARK: - Keys

    /// Keys the capture claims before the responder chain: `Space`, `F`, `↩`, and
    /// `Esc`. Modified keys belong to the system and to Slots' menus.
    private func handleKey(_ event: NSEvent) -> Bool {
        // Caps lock is not a modifier here: it must not stop `Space` or `Esc`.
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

    /// `F` or `↩`: the whole screen the pointer is on.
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

    // MARK: - Capture

    private func capture(windowAt point: CGPoint) {
        guard let target = ScreenCapture.target(at: ScreenCoordinates.quartz(point)) else {
            cancel()
            return
        }
        capture(origin: target.frame, on: screen(holding: target.frame)) {
            try await ScreenCapture.captured(window: target.window)
        }
    }

    /// Ends the surface, then reads the frame after it. The stage is emptied and
    /// transparent first, so no part of Slots is in the image. `rect` is where the
    /// Shot came from, in AppKit's screen space.
    private func capture(
        origin rect: NSRect,
        on screen: NSScreen?,
        take: @escaping () async throws -> ScreenCapture.Captured?
    ) {
        end()
        Task {
            // One composited frame, so the emptied stage is really gone.
            try? await Task.sleep(for: .milliseconds(50))
            do {
                guard let captured = try await take() else {
                    finishRecapture(nil)
                    return
                }
                // Re-capture's image belongs to the Shot its editor already has, and files
                // nothing.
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

    /// Follows the window under the pointer while in window mode. The answer must
    /// be the window a click would take, which is the frontmost one at the point:
    /// a still-highlighted window is not a reason to skip one in front of it.
    private func highlight(at point: CGPoint) {
        let target = ScreenCapture.target(at: ScreenCoordinates.quartz(point))
        guard target?.window != highlightedID else { return }
        highlightedID = target?.window
        highlightedWindow = target?.frame
    }

    private func screen(containing point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) }
    }

    /// The screen a captured rect belongs to: the one holding its middle.
    private func screen(holding rect: NSRect) -> NSScreen? {
        screen(containing: CGPoint(x: rect.midX, y: rect.midY))
    }

    private func report(_ error: any Error) {
        FileHandle.standardError.write(Data("Slots could not capture: \(error)\n".utf8))
    }

    /// Virtual key codes, which is what a key event carries.
    private enum Key {
        static let space: UInt16 = 49
        static let f: UInt16 = 3
        static let returnKey: UInt16 = 36
        static let enter: UInt16 = 76
        static let escape: UInt16 = 53
    }
}
