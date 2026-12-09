import AppKit

/// The system cursor is hidden for the length of a capture, on every display, so
/// the overlay's own `+` is the only pointer.
///
/// `NSCursor.hide()` counts per application, and a capture never activates Slots,
/// so this asks the display server instead. The display server ignores a hide from
/// an app that is not frontmost unless its connection sets `SetsCursorInBackground`,
/// a private property with no public equivalent; without it the arrow stays on
/// screen beside the overlay's `+`.
@MainActor
enum Cursor {
    private static var isHidden = false
    private static var setsCursorInBackground = false

    static func hide() {
        guard !isHidden else { return }
        isHidden = true
        allowCursorInBackground()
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

    private static func allowCursorInBackground() {
        guard !setsCursorInBackground else { return }
        let connection = _CGSDefaultConnection()
        let status = CGSSetConnectionProperty(
            connection, connection, "SetsCursorInBackground" as CFString, kCFBooleanTrue
        )
        setsCursorInBackground = status == CGError.success.rawValue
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

@_silgen_name("_CGSDefaultConnection")
private func _CGSDefaultConnection() -> Int32

@_silgen_name("CGSSetConnectionProperty")
private func CGSSetConnectionProperty(
    _ connection: Int32, _ target: Int32, _ key: CFString, _ value: CFTypeRef
) -> Int32
