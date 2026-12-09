import CoreGraphics
import Foundation
@testable import SlotsKit
import Testing

/// Editing one Shot: the Store's own write, the editor session's undo, and the session's end
/// (spec: Model, Store, Undo and Re-capture).
@Suite(.serialized)
@MainActor
struct EditTests {
    /// A saved Shot with a real white capture, so its cache can be rendered and read back.
    private func savedShot(in root: URL, pixelSize: CGSize = CGSize(width: 40, height: 30)) throws -> Shot.ID {
        try writeShot(in: root, pixelSize: pixelSize, scale: 1, original: try whitePNG(pixelSize))
    }

    // MARK: - The Store's edit

    @Test func anEditIsInMemoryAtOnceAndOnDiskAfterFlush() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try savedShot(in: root)
        let store = try Store(root: root)
        var shot = try #require(store.shots[id])
        shot.comment = "Look here"
        store.updateShot(shot)

        #expect(store.shots[id]?.comment == "Look here")
        #expect(try shotOnDisk(root, id)["comment"] as? String == "")

        try await store.flush()

        #expect(try shotOnDisk(root, id)["comment"] as? String == "Look here")
    }

    @Test func anEditReRendersTheShotsCache() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try savedShot(in: root)
        let store = try Store(root: root)
        // The cache as the launch leaves it: the white capture with nothing drawn on it.
        await store.flattenAllShots()
        #expect(try bitmap(try #require(flattenedPNG(in: root, id))).redCount == 0)

        var shot = try #require(store.shots[id])
        shot.markup.marks = [Mark(kind: .rect(frame: CGRect(x: 4, y: 4, width: 6, height: 6)), style: .init(filled: true))]
        store.updateShot(shot)
        // The edit's own render, not a later read: no one asked for the cache here.
        await store.refreshes[id]?.value

        let image = try bitmap(try #require(flattenedPNG(in: root, id)))
        #expect(isRed(image.pixel(x: 6, y: 6)))
    }
}
