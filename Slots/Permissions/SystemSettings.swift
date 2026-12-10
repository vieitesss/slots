import ApplicationServices
import AppKit

@MainActor
enum SystemSettings {
    enum Pane {
        case screenRecording
        case accessibility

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
    private static let appearDelay: Duration = .milliseconds(400)
    private static let settleDelay: Duration = .milliseconds(400)
    /// macOS defers a quit — an auth prompt, a sheet — and the quit then never finishes on
    /// its own, so the reopen waits at most this long and is abandoned past it.
    private static let quitTimeout: Duration = .seconds(3)

    private static var bringForward: Task<Void, Never>?

    static func open(_ pane: Pane) {
        NSWorkspace.shared.open(pane.url)
        cancelBringForward()
        bringForward = Task { await bringToFront(pane) }
    }

    static func cancelBringForward() {
        bringForward?.cancel()
        bringForward = nil
    }

    static var isRunning: Bool { running() != nil }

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

    private static func bringToFront(_ pane: Pane) async {
        try? await Task.sleep(for: appearDelay)
        guard !Task.isCancelled else { return }
        guard AXIsProcessTrusted() else {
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

    private static let exitPoll: Duration = .milliseconds(25)

    private static func waitUntilQuit() async -> Bool {
        let deadline = ContinuousClock.now + quitTimeout
        while running() != nil {
            guard !Task.isCancelled, ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: exitPoll)
        }
        return !Task.isCancelled
    }

    private static func window(of app: AXUIElement) -> AXUIElement? {
        for attribute in [kAXMainWindowAttribute, kAXFocusedWindowAttribute] {
            if let window = element(app, attribute) { return window }
        }
        guard let windows = value(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        return windows.first
    }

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

    private static var screenHoldingPointer: NSScreen? {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pointer) }
    }
}
