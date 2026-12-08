import AppKit

/// The system cursor is hidden for the length of a capture, on every display, so
/// the overlay's own `+` is the only pointer.
///
/// `NSCursor.hide()` counts per application, and a capture never activates Slots,
/// so this asks the display server instead.
@MainActor
enum Cursor {
    private static var isHidden = false

    static func hide() {
        guard !isHidden else { return }
        isHidden = true
        for display in displays() {
            CGDisplayHideCursor(display)
        }
    }

    static func show() {
        guard isHidden else { return }
        isHidden = false
        for display in displays() {
            CGDisplayShowCursor(display)
        }
    }

    private static func displays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
            return [CGMainDisplayID()]
        }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else {
            return [CGMainDisplayID()]
        }
        return displays
    }
}
