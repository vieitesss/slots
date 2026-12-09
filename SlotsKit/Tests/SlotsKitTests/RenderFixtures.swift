import CoreGraphics
import Foundation
import ImageIO
@testable import SlotsKit
import UniformTypeIdentifiers

/// The bytes of one decoded PNG, in RGBA, row 0 at the top.
struct Bitmap {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    /// The pixel at image coordinates from the top left.
    func pixel(x: Int, y: Int) -> (red: UInt8, green: UInt8, blue: UInt8) {
        let offset = (y * width + x) * 4
        return (bytes[offset], bytes[offset + 1], bytes[offset + 2])
    }

    /// Whether any pixel near a point is red enough to be a mark, not a background.
    func hasRed(near point: CGPoint, radius: Int = 4) -> Bool {
        anyPixel(near: point, radius: radius, where: isRed)
    }

    /// Whether any pixel near a point is drawn on, on a white capture.
    func hasInk(near point: CGPoint, radius: Int = 4) -> Bool {
        anyPixel(near: point, radius: radius) { $0.red < 245 || $0.green < 245 || $0.blue < 245 }
    }

    private func anyPixel(
        near point: CGPoint,
        radius: Int,
        where test: ((red: UInt8, green: UInt8, blue: UInt8)) -> Bool
    ) -> Bool {
        for y in max(0, Int(point.y) - radius)...min(height - 1, Int(point.y) + radius) {
            for x in max(0, Int(point.x) - radius)...min(width - 1, Int(point.x) + radius) {
                if test(pixel(x: x, y: y)) { return true }
            }
        }
        return false
    }

    var redCount: Int {
        var count = 0
        for y in 0..<height {
            for x in 0..<width where isRed(pixel(x: x, y: y)) {
                count += 1
            }
        }
        return count
    }
}

func isRed(_ pixel: (red: UInt8, green: UInt8, blue: UInt8)) -> Bool {
    pixel.red > 180 && pixel.green < 110 && pixel.blue < 110
}

func isGreen(_ pixel: (red: UInt8, green: UInt8, blue: UInt8)) -> Bool {
    pixel.green > 150 && pixel.red < 120 && pixel.blue < 130
}

func isBlue(_ pixel: (red: UInt8, green: UInt8, blue: UInt8)) -> Bool {
    pixel.blue > 180 && pixel.red < 120 && pixel.green < 160
}

/// A PNG the test can read back as truth, without the kit's own types.
func bitmap(_ png: Data) throws -> Bitmap {
    guard let source = CGImageSourceCreateWithData(png as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { throw FixtureError.badPNG }
    return try bitmap(image)
}

/// An image the test can read back as truth, without the kit's own types.
func bitmap(_ image: CGImage) throws -> Bitmap {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { throw FixtureError.badPNG }

    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    guard let context = CGContext(
        data: &bytes,
        width: image.width,
        height: image.height,
        bitsPerComponent: 8,
        bytesPerRow: image.width * 4,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { throw FixtureError.badPNG }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return Bitmap(width: image.width, height: image.height, bytes: bytes)
}

enum FixtureError: Error {
    case badPNG
}

/// A real, opaque PNG whose top half is `top` and bottom half is `bottom`, in sRGB.
func twoTonePNG(
    _ pixelSize: CGSize,
    top: (CGFloat, CGFloat, CGFloat),
    bottom: (CGFloat, CGFloat, CGFloat)
) throws -> Data {
    let width = Int(pixelSize.width)
    let height = Int(pixelSize.height)
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
              data: nil,
              width: width,
              height: height,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: space,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          )
    else { throw FixtureError.badPNG }

    // The bitmap's own space runs from the bottom left, so the top half is the upper half.
    context.setFillColor(CGColor(srgbRed: bottom.0, green: bottom.1, blue: bottom.2, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height / 2))
    context.setFillColor(CGColor(srgbRed: top.0, green: top.1, blue: top.2, alpha: 1))
    context.fill(CGRect(x: 0, y: height / 2, width: width, height: height / 2))

    guard let image = context.makeImage(),
          let data = CFDataCreateMutable(nil, 0),
          let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    else { throw FixtureError.badPNG }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw FixtureError.badPNG }
    return data as Data
}

func whitePNG(_ pixelSize: CGSize) throws -> Data {
    try twoTonePNG(pixelSize, top: (1, 1, 1), bottom: (1, 1, 1))
}

/// A real, opaque PNG whose left half is `left` and right half is `right`, in sRGB.
func splitPNG(
    _ pixelSize: CGSize,
    left: (CGFloat, CGFloat, CGFloat),
    right: (CGFloat, CGFloat, CGFloat)
) throws -> Data {
    let width = Int(pixelSize.width)
    let height = Int(pixelSize.height)
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
              data: nil,
              width: width,
              height: height,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: space,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          )
    else { throw FixtureError.badPNG }

    context.setFillColor(CGColor(srgbRed: left.0, green: left.1, blue: left.2, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
    context.setFillColor(CGColor(srgbRed: right.0, green: right.1, blue: right.2, alpha: 1))
    context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))

    guard let image = context.makeImage(),
          let data = CFDataCreateMutable(nil, 0),
          let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    else { throw FixtureError.badPNG }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw FixtureError.badPNG }
    return data as Data
}

// MARK: - Markup as files

func jsonPoint(_ point: CGPoint) -> [Double] {
    [Double(point.x), Double(point.y)]
}

func jsonRect(_ rect: CGRect) -> [[Double]] {
    [jsonPoint(rect.origin), [Double(rect.width), Double(rect.height)]]
}

/// One Mark, as `shot.json` carries it.
func jsonMark(
    _ kind: [String: Any],
    ink: String = "red",
    weight: String = "medium",
    filled: Bool = false,
    zoom: Int = 2
) -> [String: Any] {
    [
        "id": UUID().uuidString,
        "kind": kind,
        "style": ["ink": ink, "weight": weight, "filled": filled, "zoom": zoom],
    ]
}

func rectMark(_ frame: CGRect, ink: String = "red", filled: Bool = true) -> [String: Any] {
    jsonMark(["rect": ["frame": jsonRect(frame)]], ink: ink, filled: filled)
}

func ellipseMark(_ frame: CGRect, ink: String = "red", filled: Bool = false) -> [String: Any] {
    jsonMark(["ellipse": ["frame": jsonRect(frame)]], ink: ink, filled: filled)
}

func lineMark(from: CGPoint, to: CGPoint, weight: String = "medium") -> [String: Any] {
    jsonMark(["line": ["from": jsonPoint(from), "to": jsonPoint(to)]], weight: weight)
}

func arrowMark(from: CGPoint, to: CGPoint) -> [String: Any] {
    jsonMark(["arrow": ["from": jsonPoint(from), "to": jsonPoint(to)]])
}

func textMark(_ text: String, in frame: CGRect, fontSize: CGFloat, filled: Bool = false) -> [String: Any] {
    jsonMark(["text": ["text": text, "frame": jsonRect(frame), "fontSize": Double(fontSize)]], filled: filled)
}

func penMark(_ points: [CGPoint]) -> [String: Any] {
    jsonMark(["pen": ["points": points.map(jsonPoint)]])
}

func highlighterMark(_ points: [CGPoint]) -> [String: Any] {
    jsonMark(["highlighter": ["points": points.map(jsonPoint)]], ink: "yellow", weight: "thick")
}

func loupeMark(center: CGPoint, radius: CGFloat, zoom: Int = 2) -> [String: Any] {
    jsonMark(["loupe": ["center": jsonPoint(center), "radius": Double(radius)]], zoom: zoom)
}

// MARK: - Shot folders

/// Writes one Shot's folder and a `library.json` that references it, as a capture would.
@discardableResult
func writeShot(
    in root: URL,
    id: Shot.ID = UUID(),
    pixelSize: CGSize,
    scale: CGFloat,
    crop: CGRect? = nil,
    marks: [[String: Any]] = [],
    comment: String = "",
    original: Data
) throws -> Shot.ID {
    let folder = root.appending(path: "Shots/\(id.uuidString.lowercased())", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try original.write(to: folder.appending(path: "original.png"))

    var shot: [String: Any] = [
        "version": 1,
        "id": id.uuidString,
        "captured": "2026-01-02T03:04:05Z",
        "original": "original.png",
        "pixelSize": [Double(pixelSize.width), Double(pixelSize.height)],
        "scale": Double(scale),
        "comment": comment,
    ]
    if let crop {
        shot["crop"] = jsonRect(crop)
    }
    if !marks.isEmpty {
        shot["markup"] = ["marks": marks]
    }
    try JSONSerialization.data(withJSONObject: shot).write(to: folder.appending(path: "shot.json"))

    let empty = ["shots": [String]()]
    var slots: [[String: Any]] = Array(repeating: empty, count: 5)
    slots[0] = ["shots": [id.uuidString]]
    let library: [String: Any] = ["version": 1, "currentSlot": 1, "slots": slots]
    try JSONSerialization.data(withJSONObject: library).write(to: root.appending(path: "library.json"))
    return id
}

/// The cache file's bytes, or `nil` when it was never written.
func flattenedPNG(in root: URL, _ id: Shot.ID) -> Data? {
    try? Data(contentsOf: shotFolder(root, id).appending(path: "flattened.png"))
}

/// Ages a file so a test can say what is newer than what.
func setModified(_ date: Date, of url: URL) throws {
    try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
}

// MARK: - Holding the cache

/// Holds `FlattenedCache` at its seams, so a test says exactly when a render runs and can put a
/// request in the window between a refresh and the render it waits for.
actor SeamGate {
    private var arrivals: [FlattenedCache.Seam] = []
    private var waiter: CheckedContinuation<FlattenedCache.Seam?, Never>?
    private var parked: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false

    /// Records a seam, holding a finished render there until the gate opens.
    func reach(_ point: FlattenedCache.Seam) async {
        wake(point)
        guard point == .rendered, !isOpen else { return }
        await withCheckedContinuation { parked.append($0) }
    }

    /// Lets every render waiting here run on, and leaves later ones alone.
    func open() {
        isOpen = true
        let waiting = parked
        parked = []
        for continuation in waiting { continuation.resume() }
    }

    /// The next seam reached, or nil when the test gives up: a seam that never arrives fails a
    /// test instead of leaving the suite waiting for it.
    func next(within limit: Duration) async -> FlattenedCache.Seam? {
        if !arrivals.isEmpty { return arrivals.removeFirst() }
        let giveUp = Task {
            guard (try? await Task.sleep(for: limit)) != nil else { return }
            self.stopWaiting()
        }
        defer { giveUp.cancel() }
        return await withCheckedContinuation { waiter = $0 }
    }

    /// Nothing stays held behind a failed expectation, or the next test inherits the wait.
    private func stopWaiting() {
        open()
        wake(nil)
    }

    private func wake(_ point: FlattenedCache.Seam?) {
        if let waiter {
            self.waiter = nil
            waiter.resume(returning: point)
        } else if let point {
            arrivals.append(point)
        }
    }
}
