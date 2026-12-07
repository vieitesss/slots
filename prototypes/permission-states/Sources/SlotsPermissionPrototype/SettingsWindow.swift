import AppKit
import ApplicationServices

/// Opens System Settings at a permission's list and brings its window to the front, wherever it was before:
/// behind other windows, minimised, half off screen, or closed.
///
/// With Accessibility (simulated `centre`, and the process really trusted), the window is also centred on the
/// screen under the pointer. Without it, System Settings is quit and opened again, which brings it to the front
/// but leaves it where macOS restores it. Run from a terminal that has Accessibility, the prototype really has it.
@MainActor enum SettingsWindow {
  static let bundleID = "com.apple.systempreferences"

  static func open(_ p: Permission, centre: Bool, then done: @escaping () -> Void) {
    let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(p.anchor)")!
    if centre && AXIsProcessTrusted() {
      NSWorkspace.shared.open(url)
      waitForWindow(tries: 50) { found in
        if found {
          bringForward()
          // The pane switch can resize the window after it appears; centre it again once it settles.
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { bringForward() }
          Store.shared.note("Settings centred at \(p.title)")
        }
        done()
      }
    } else if let running = app {
      running.terminate()
      waitForQuit(of: running, tries: 50) {
        NSWorkspace.shared.open(url)
        Store.shared.note("Settings reopened at \(p.title), not centred (no AX)")
        done()
      }
    } else {
      NSWorkspace.shared.open(url)
      Store.shared.note("Settings opened at \(p.title), not centred (no AX)")
      done()
    }
  }

  private static var app: NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
  }

  private static func window(of appElement: AXUIElement) -> AXUIElement? {
    var value: CFTypeRef?
    if AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &value) == .success, let value {
      return (value as! AXUIElement)
    }
    guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value) == .success,
          let windows = value as? [AXUIElement] else { return nil }
    return windows.first
  }

  /// Un-minimises the window, moves it to the centre of the screen under the pointer, and makes Settings frontmost.
  private static func bringForward() {
    guard let running = app else { return }
    let appElement = AXUIElementCreateApplication(running.processIdentifier)
    guard let win = window(of: appElement) else { return }

    AXUIElementSetAttributeValue(win, kAXMinimizedAttribute as CFString, kCFBooleanFalse)

    var sizeRef: CFTypeRef?
    var size = CGSize(width: 740, height: 620)
    if AXUIElementCopyAttributeValue(win, kAXSizeAttribute as CFString, &sizeRef) == .success, let sizeRef {
      AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
    }

    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main!
    let visible = screen.visibleFrame
    // AX uses top-left coordinates from the top of the primary screen; AppKit uses bottom-left.
    let primaryHeight = NSScreen.screens[0].frame.height
    var origin = CGPoint(x: visible.midX - size.width / 2,
                         y: primaryHeight - (visible.midY + size.height / 2))
    let position = AXValueCreate(.cgPoint, &origin)!
    AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, position)

    AXUIElementPerformAction(win, kAXRaiseAction as CFString)
    AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    running.activate()
  }

  private static func waitForWindow(tries: Int, _ done: @escaping (Bool) -> Void) {
    if let running = app, window(of: AXUIElementCreateApplication(running.processIdentifier)) != nil {
      done(true)
    } else if tries == 0 {
      done(false)
    } else {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { waitForWindow(tries: tries - 1, done) }
    }
  }

  private static func waitForQuit(of running: NSRunningApplication, tries: Int, _ done: @escaping () -> Void) {
    if running.isTerminated || tries == 0 {
      done()
    } else {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { waitForQuit(of: running, tries: tries - 1, done) }
    }
  }
}
