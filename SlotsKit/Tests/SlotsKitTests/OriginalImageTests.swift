import CoreGraphics
import Foundation
@testable import SlotsKit
import Testing

@Suite(.serialized)
@MainActor
struct OriginalImageTests {
    private let redRect = Mark(
        kind: .rect(frame: CGRect(x: 4, y: 4, width: 6, height: 6)),
        style: .init(filled: true)
    )

    @Test func theOriginalIsTheCaptureAndNotTheFlattenedImage() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let size = CGSize(width: 40, height: 30)
        let id = try writeShot(in: root, pixelSize: size, scale: 1, original: try whitePNG(size))
        let store = try Store(root: root)

        var shot = try #require(store.shots[id])
        shot.markup.marks = [redRect]
        store.updateShot(shot)

        #expect(try bitmap(try await store.flattenedPNG(for: id)).redCount > 0)

        let original = try await store.originalImage(for: id, maxPixelSize: 400)
        #expect(original.width == 40)
        #expect(original.height == 30)
        #expect(try bitmap(original).redCount == 0)
    }

    @Test func theOriginalAtItsCapturedSizeIsNotDownsampled() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let size = CGSize(width: 1200, height: 800)
        let id = try writeShot(in: root, pixelSize: size, scale: 2, original: try whitePNG(size))
        let store = try Store(root: root)

        let original = try await store.originalImage(for: id)
        #expect(original.width == 1200)
        #expect(original.height == 800)
    }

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
