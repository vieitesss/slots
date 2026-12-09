import ApplicationServices
import AppKit

/// System Settings, entered at the one pane the user has to touch: the deep link
/// opens it, and the window is then brought to the front where the user can see it.
///
/// With Accessibility, Slots can move that window, so it unminimises it, centres it
/// on the pointer's screen, raises it, and makes System Settings frontmost. Without
/// Accessibility it cannot, so it quits System Settings and reopens it, which puts
/// the window in front at its last saved frame.
@MainActor
enum SystemSettings {
    /// The two panes Slots sends the user to.
    enum Pane {
        case screenRecording
        case accessibility

        /// The name the panes carry in System Settings, and in Slots' copy.
        var name: String {
            switch self {
            case .screenRecording: "Screen Recording"
            case .accessibility: "Accessibility"
            }
        }

        /// The private deep link into one Privacy pane.
        var url: URL {
            switch self {
            case .screenRecording:
                URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
            case .accessibility:
                URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
            }
        }
    }

    private static let bundleID = "com.apple.systempreferences"
    /// How long the window gets to appear before Slots reaches for it.
    private static let appearDelay: Duration = .milliseconds(400)
    /// The one repeat the window move is given, once the window has settled.
    private static let settleDelay: Duration = .milliseconds(400)
    /// How long the old process is given to exit before the reopen is dropped.
    ///
    /// macOS defers a quit — an auth prompt, a sheet — and then the quit never finishes
    /// on its own. Past this the reopen is abandoned: a deferred quit has already left
    /// the window the user was sent to on screen.
    private static let quitTimeout: Duration = .seconds(3)

    /// The one bring-forward in flight. A new Allow… cancels it, so two flows never
    /// quit and reopen System Settings over each other.
    private static var bringForward: Task<Void, Never>?

    /// Opens `pane` and brings its window to the front. Every Allow… takes this path.
    static func open(_ pane: Pane) {
        NSWorkspace.shared.open(pane.url)
        cancelBringForward()
        bringForward = Task { await bringToFront(pane) }
    }

    /// Stops the one bring-forward in flight and drops its reopen.
    ///
    /// Without this a quit that macOS deferred keeps a wait alive, and the moment the
    /// user quits System Settings by hand Slots answers by reopening it. `GrantFlow`
    /// calls this when the bar closes and when the grant lands.
    static func cancelBringForward() {
        bringForward?.cancel()
        bringForward = nil
    }

    /// Whether System Settings is running, which is what keeps the grant bar up: the
    /// user quitting it ends the flow.
    static var isRunning: Bool { running() != nil }

    /// The frame of System Settings' window, in AppKit's screen space, which is where
    /// the grant bar draws itself.
    ///
    /// `CGWindowListCopyWindowInfo` reports window bounds without Accessibility and
    /// without Screen Recording, which is what makes this the place to sit beside.
    static func windowFrame() -> NSRect? {
        guard let pid = running()?.processIdentifier else { return nil }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        var largest: CGRect?
        for window in windows {
            let owner = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
            guard owner == pid else { continue }
            // Layer 0 is the window; the rest is its own chrome.
            guard (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 else { continue }
            guard let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.width > 0, frame.height > 0
            else { continue }
            if largest == nil || frame.width * frame.height > largest!.width * largest!.height {
                largest = frame
            }
        }
        return largest.map(ScreenCoordinates.appKit)
    }

    // MARK: - Bringing it forward

    private static func bringToFront(_ pane: Pane) async {
        try? await Task.sleep(for: appearDelay)
        // A cancelled task stops before it touches System Settings, which the flow that
        // replaced it is now handling.
        guard !Task.isCancelled else { return }
        guard AXIsProcessTrusted() else {
            // No Accessibility, so the window cannot be moved into view: quit it and
            // reopen the pane, which puts it in front at its last saved frame.
            running()?.terminate()
            // The reopen waits for the old process to be gone. `open` for an app that is
            // still quitting is refused, and a refused reopen leaves the user with no
            // System Settings at all — the window they were sent to never appears. A
            // quit that is still deferred a few seconds later is left alone instead.
            guard await waitUntilQuit() else { return }
            NSWorkspace.shared.open(pane.url)
            return
        }
        reveal()
        try? await Task.sleep(for: settleDelay)
        guard !Task.isCancelled else { return }
        reveal()
    }

    /// Unminimises System Settings' window, centres it on the pointer's screen, raises
    /// it, and makes System Settings frontmost.
    private static func reveal() {
        guard let app = running() else { return }
        let systemSettings = AXUIElementCreateApplication(app.processIdentifier)
        guard let window = window(of: systemSettings) else {
            AXUIElementSetAttributeValue(systemSettings, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            return
        }
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        if let screen = screenHoldingPointer, let frame = frame(of: window) {
            // AX speaks Quartz's top-left space; the screen's frame is AppKit's, so the
            // centre is worked out there and written back here.
            let appKit = ScreenCoordinates.appKit(frame)
            let visible = screen.visibleFrame
            let centre = CGPoint(
                x: (visible.midX - appKit.width / 2).rounded(),
                y: (visible.midY - appKit.height / 2).rounded()
            )
            var origin = ScreenCoordinates.quartz(NSRect(origin: centre, size: appKit.size)).origin
            if let position = AXValueCreate(.cgPoint, &origin) {
                AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
            }
        }
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(systemSettings, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    private static func running() -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
    }

    /// How often the reopen looks for the old process.
    private static let exitPoll: Duration = .milliseconds(25)

    /// Waits until System Settings has exited, and says whether it did — and whether
    /// anyone still wants the reopen.
    ///
    /// A quit it defers is not a problem: while the process is up its window is on
    /// screen, which is what the user came for, and reopening underneath a quit that has
    /// been agreed to but not finished would leave nothing behind. So the wait is bounded
    /// and cancelled from outside rather than held: a wait that outlived the grant bar
    /// would reopen System Settings the moment the user quit it by hand.
    private static func waitUntilQuit() async -> Bool {
        let deadline = ContinuousClock.now + quitTimeout
        while running() != nil {
            guard !Task.isCancelled, ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: exitPoll)
        }
        return !Task.isCancelled
    }

    /// The window System Settings shows the pane in: its main window, and the first one
    /// if it has none marked.
    private static func window(of app: AXUIElement) -> AXUIElement? {
        for attribute in [kAXMainWindowAttribute, kAXFocusedWindowAttribute] {
            if let window = element(app, attribute) { return window }
        }
        guard let windows = value(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        return windows.first
    }

    /// A window's frame, taken from the AX layer in Quartz's space: the same space the
    /// position is written back in.
    private static func frame(of window: AXUIElement) -> NSRect? {
        guard let position = axValue(window, kAXPositionAttribute),
              let size = axValue(window, kAXSizeAttribute)
        else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position, .cgPoint, &origin), AXValueGetValue(size, .cgSize, &extent) else {
            return nil
        }
        return NSRect(origin: origin, size: extent)
    }

    private static func element(_ app: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let value = value(app, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private static func axValue(_ window: AXUIElement, _ attribute: String) -> AXValue? {
        guard let value = value(window, attribute), CFGetTypeID(value) == AXValueGetTypeID() else {
            return nil
        }
        return unsafeDowncast(value, to: AXValue.self)
    }

    /// The AX attribute's value, untyped: `AXUIElementCopyAttributeValue` speaks
    /// `CFTypeRef`, and each caller knows the type it asked for.
    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else {
            return nil
        }
        return result
    }

    /// The screen a new window belongs on: the one the pointer is on.
    private static var screenHoldingPointer: NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pointer) }
    }
}
