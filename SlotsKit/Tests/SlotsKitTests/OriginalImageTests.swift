import CoreGraphics
import Foundation
@testable import SlotsKit
import Testing

/// The Shot's untouched capture, as the editor reads it to draw its Markup over
/// (spec 24, story 62).
@Suite(.serialized)
@MainActor
struct OriginalImageTests {
    /// One red rectangle, small enough to sit inside a 40x30 point capture.
    private let redRect = Mark(
        kind: .rect(frame: CGRect(x: 4, y: 4, width: 6, height: 6)),
        style: .init(filled: true)
    )

    /// The editor's image is the capture, not the flattened one Copy reads: the Markup is drawn
    /// over it, so a mark stays editable after it is saved.
    @Test func theOriginalIsTheCaptureAndNotTheFlattenedImage() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let size = CGSize(width: 40, height: 30)
        let id = try writeShot(in: root, pixelSize: size, scale: 1, original: try whitePNG(size))
        let store = try Store(root: root)

        var shot = try #require(store.shots[id])
        shot.markup.marks = [redRect]
        store.updateShot(shot)

        // The flattened image has the mark drawn into it.
        #expect(try bitmap(try await store.flattenedPNG(for: id)).redCount > 0)

        // The original does not: it is the white capture the mark was drawn on.
        let original = try await store.originalImage(for: id, maxPixelSize: 400)
        #expect(original.width == 40)
        #expect(original.height == 30)
        #expect(try bitmap(original).redCount == 0)
    }

    /// The longest side is `maxPixelSize`, so the editor asks for the size it draws rather than
    /// the capture's own pixels.
    @Test func theOriginalIsDownsampledToTheLongestSideAskedFor() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let size = CGSize(width: 400, height: 200)
        let id = try writeShot(in: root, pixelSize: size, scale: 1, original: try whitePNG(size))
        let store = try Store(root: root)

        let original = try await store.originalImage(for: id, maxPixelSize: 100)
        #expect(original.width == 100)
        #expect(original.height == 50)
    }

    /// A Re-capture writes a new capture under a name of its own: the editor reads that one.
    @Test func theOriginalFollowsARecapture() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let size = CGSize(width: 40, height: 30)
        let id = try writeShot(in: root, pixelSize: size, scale: 1, original: try whitePNG(size))
        let store = try Store(root: root)
        let session = EditSession(shot: id, store: store)
        let fresh = try twoTonePNG(size, top: (1, 0, 0), bottom: (1, 0, 0))

        try session.recapture(png: fresh, pixelSize: size, scale: 1)

        let original = try await store.originalImage(for: id, maxPixelSize: 400)
        #expect(try bitmap(original).redCount > 0)
    }

    /// A Shot the Store does not hold has no capture to read.
    @Test func aShotTheStoreDoesNotHoldIsAnError() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let missing = Shot.ID()
        await #expect(throws: RenderError.unknownShot(missing)) {
            _ = try await store.originalImage(for: missing, maxPixelSize: 400)
        }
    }
}
