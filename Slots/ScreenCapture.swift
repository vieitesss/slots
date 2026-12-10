import AppKit
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

/// ScreenCaptureKit behind the three things a capture needs: the window under the
/// pointer, a region or a whole screen, and one window. The result is a lossless
/// PNG at the captured pixel resolution, 2× on a Retina display.
enum ScreenCapture {
    enum Failure: Error {
        /// The captured image would not encode as a PNG.
        case encoding
    }

    /// One capture, with the size it covered in points so `scale` can be measured.
    struct Captured {
        let image: CGImage
        let points: CGSize

        var pixelSize: CGSize { CGSize(width: image.width, height: image.height) }

        /// Pixels per point, taken from the image itself rather than assumed.
        var scale: CGFloat { points.width > 0 ? pixelSize.width / points.width : 1 }

        func png() throws -> Data {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(
                data,
                UTType.png.identifier as CFString,
                1,
                nil
            ) else { throw Failure.encoding }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw Failure.encoding }
            return data as Data
        }
    }

    /// What a click would capture, with the frame in AppKit's screen space.
    struct Target {
        let window: CGWindowID
        let frame: NSRect
    }

    /// The frontmost normal window under a point in Quartz's screen space.
    ///
    /// `CGWindowListCopyWindowInfo` is what knows the stacking order; the menu
    /// bar, the Dock, and Slots' own windows are not candidate targets.
    static func target(at point: CGPoint) -> Target? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let own = ProcessInfo.processInfo.processIdentifier
        for window in windows {
            let owner = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
            guard owner != own else { continue }
            // Layer 0 is an ordinary window; everything else is chrome.
            guard (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 else { continue }
            guard let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.width > 0, frame.height > 0, frame.contains(point),
                  let number = window[kCGWindowNumber as String] as? NSNumber
            else { continue }
            return Target(window: number.uint32Value, frame: ScreenCoordinates.appKit(frame))
        }
        return nil
    }

    /// A region, or a whole screen, in AppKit's screen space.
    ///
    /// The filter leaves out Slots' own windows, so the image never shows the stage
    /// while screen recorders and screen sharing still do.
    static func captured(region: NSRect) async throws -> Captured? {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let area = ScreenCoordinates.quartz(region)
        guard let display = content.displays.first(where: {
            $0.frame.contains(CGPoint(x: area.midX, y: area.midY))
        }) else { return nil }
        let own = ProcessInfo.processInfo.processIdentifier
        let filter = SCContentFilter(
            display: display,
            excludingApplications: content.applications.filter { $0.processID == own },
            exceptingWindows: []
        )
        let configuration = SCScreenshotConfiguration()
        configuration.showsCursor = false
        // Points from the display's own top left.
        configuration.sourceRect = area.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        let scale = scale(at: CGPoint(x: region.midX, y: region.midY))
        configuration.width = max(1, Int((region.width * scale).rounded()))
        configuration.height = max(1, Int((region.height * scale).rounded()))
        let output = try await SCScreenshotManager.captureScreenshot(
            contentFilter: filter,
            configuration: configuration
        )
        guard let image = output.sdrImage else { return nil }
        return Captured(image: image, points: region.size)
    }

    /// One window, at its own pixel resolution.
    static func captured(window: CGWindowID) async throws -> Captured? {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == window }) else { return nil }
        let configuration = SCScreenshotConfiguration()
        configuration.showsCursor = false
        let frame = ScreenCoordinates.appKit(window.frame)
        let scale = scale(at: CGPoint(x: frame.midX, y: frame.midY))
        configuration.width = max(1, Int((frame.width * scale).rounded()))
        configuration.height = max(1, Int((frame.height * scale).rounded()))
        let output = try await SCScreenshotManager.captureScreenshot(
            contentFilter: SCContentFilter(desktopIndependentWindow: window),
            configuration: configuration
        )
        guard let image = output.sdrImage else { return nil }
        return Captured(image: image, points: frame.size)
    }

    /// Whether Slots may read other apps' windows, which is what Screen Recording
    /// allows. The permission is granted per signed build, never per launch.
    ///
    /// `SCShareableContent` is the check: `CGPreflightScreenCaptureAccess` caches the
    /// value it read at launch, so it keeps saying no after a grant until a relaunch.
    /// Slots never asks for the permission itself; the user grants it by dragging the
    /// app into System Settings.
    static func hasAccess() async -> Bool {
        (try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)) != nil
    }

    /// Pixels per point of the display holding an AppKit screen point.
    private static func scale(at point: CGPoint) -> CGFloat {
        NSScreen.screens.first { $0.frame.contains(point) }?.backingScaleFactor ?? 1
    }
}
