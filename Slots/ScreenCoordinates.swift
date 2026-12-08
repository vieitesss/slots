import AppKit

/// Maps between the two global screen spaces a capture crosses. AppKit measures
/// from the bottom left of the main display with y up; Quartz, which
/// ScreenCaptureKit and `CGWindowListCopyWindowInfo` speak, measures from its top
/// left with y down.
enum ScreenCoordinates {
    /// The main display's top, which is where the two spaces diverge. Saturating
    /// to zero keeps the math defined while the screen list is empty.
    private static var flip: CGFloat {
        NSScreen.screens.first?.frame.maxY ?? 0
    }

    static func quartz(_ rect: NSRect) -> CGRect {
        CGRect(x: rect.minX, y: flip - rect.maxY, width: rect.width, height: rect.height)
    }

    static func quartz(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: flip - point.y)
    }

    static func appKit(_ rect: CGRect) -> NSRect {
        NSRect(x: rect.minX, y: flip - rect.maxY, width: rect.width, height: rect.height)
    }
}

extension NSScreen {
    /// The display behind this screen. `NSScreen` objects are replaced when the
    /// screen list changes; this id is not.
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
