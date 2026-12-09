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

    /// One red rectangle: the Markup every undo test here adds and takes back.
    private let redRect = Mark(
        kind: .rect(frame: CGRect(x: 4, y: 4, width: 6, height: 6)),
        style: .init(filled: true)
    )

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
        shot.markup.marks = [redRect]
        store.updateShot(shot)
        // Through the public seam: a Copy or the palette reading right after the edit waits for the
        // render it started instead of being served the image it replaced.
        let image = try bitmap(try await store.flattenedPNG(for: id))
        #expect(isRed(image.pixel(x: 6, y: 6)))
    }

    @Test func anEditRacingAFlushLeavesTheNewestShotOnDisk() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try savedShot(in: root)
        let store = try Store(root: root, debounce: .milliseconds(20))

        // An edit that lands while a flush is waiting for the edits before it must still be the
        // one the flush writes: `shot.json` is made from the Shot as it is when the write happens.
        for round in 0..<10 {
            for step in 0..<5 {
                var shot = try #require(store.shots[id])
                shot.comment = "old-\(round)-\(step)"
                store.updateShot(shot)
            }

            let flushing = Task { try await store.flush() }
            await Task.yield()
            var newest = try #require(store.shots[id])
            newest.comment = "new-\(round)"
            store.updateShot(newest)
            try await flushing.value
            try await store.flush()

            #expect(store.shots[id]?.comment == "new-\(round)")
            #expect(try shotOnDisk(root, id)["comment"] as? String == "new-\(round)")
        }
    }

    /// Puts one Comment on a Shot and leaves the write to the background writer.
    private func edit(_ id: Shot.ID, comment: String, in store: Store) throws {
        var shot = try #require(store.shots[id])
        shot.comment = comment
        store.updateShot(shot)
    }

    @Test func anEditToAGoneShotDoesNotBringItsFolderBack() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let size = CGSize(width: 20, height: 20)
        let capture = try whitePNG(size)

        // A pending Shot, discarded from the Preview while its edit waits for the debounce.
        let discarded = try store.addCapturedShot(png: capture, pixelSize: size, scale: 1)
        try edit(discarded, comment: "before Discard", in: store)
        try store.discardPendingShot()

        // A saved Shot deleted, with the undo toast gone.
        let deleted = try store.addCapturedShot(png: capture, pixelSize: size, scale: 1)
        try store.filePendingShot(into: 1)
        try edit(deleted, comment: "before Delete", in: store)
        try store.deleteShot(deleted)
        try store.finalizeDelete(deleted)

        // A saved Shot cleared away with its Slot.
        let cleared = try store.addCapturedShot(png: capture, pixelSize: size, scale: 1)
        try store.filePendingShot(into: 2)
        try edit(cleared, comment: "before Clear Slot", in: store)
        try store.clearSlot(2)

        try await store.flush()

        // A Shot the Store no longer holds is not written: no folder, no stray `shot.json`.
        for id in [discarded, deleted, cleared] {
            #expect(store.shots[id] == nil)
            #expect(FileManager.default.fileExists(atPath: shotFolder(root, id).path) == false)
        }
    }

    @Test func anEditSurvivesADeleteUndoneAfterAFlush() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try savedShot(in: root)
        let store = try Store(root: root, debounce: .milliseconds(20))

        // An edit, then a Delete whose toast is up, and a write that lands in between: the Shot
        // sits in the undo record, so that write has nothing to write.
        try edit(id, comment: "edited-before-delete", in: store)
        try store.deleteShot(id)
        try await store.flush()

        // Undo brings the Shot back, so its edit has to reach the disk again.
        try store.undoDelete(id)
        try await store.flushForQuit()

        #expect(try shotOnDisk(root, id)["comment"] as? String == "edited-before-delete")
        #expect(try Store(root: root).shots[id]?.comment == "edited-before-delete")
    }

    // MARK: - The editor session

    @Test func undoAndRedoCoverMarkupCropAndComment() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try savedShot(in: root)
        let store = try Store(root: root)
        let session = EditSession(shot: id, store: store)
        let crop = CGRect(x: 2, y: 3, width: 10, height: 10)

        session.edit { $0.markup.marks = [redRect] }
        session.edit { $0.crop = crop }
        session.edit { $0.comment = "A note" }

        #expect(store.shots[id]?.markup.marks == [redRect])
        #expect(store.shots[id]?.crop == crop)
        #expect(store.shots[id]?.comment == "A note")

        // One change is one step, newest first.
        session.undoManager.undo()
        #expect(store.shots[id]?.comment.isEmpty == true)
        #expect(store.shots[id]?.crop == crop)
        #expect(store.shots[id]?.markup.marks == [redRect])

        session.undoManager.undo()
        #expect(store.shots[id]?.crop == nil)
        #expect(store.shots[id]?.markup.marks == [redRect])

        session.undoManager.undo()
        #expect(store.shots[id]?.markup.marks.isEmpty == true)
        #expect(session.undoManager.canUndo == false)

        // Redo walks the same steps forward again.
        session.undoManager.redo()
        #expect(store.shots[id]?.markup.marks == [redRect])
        session.undoManager.redo()
        #expect(store.shots[id]?.crop == crop)
        session.undoManager.redo()
        #expect(store.shots[id]?.comment == "A note")
        #expect(session.undoManager.canRedo == false)
    }

    /// Under a drawn crop box `⌘Z` may undo the Comment's typing and nothing else, so the session
    /// tells a Comment step from a Markup one at the top of either stack (spec 24, Undo).
    @Test func aCommentStepIsTheOneUndoCanTellFromMarkup() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try savedShot(in: root)
        let store = try Store(root: root)
        let session = EditSession(shot: id, store: store)

        session.edit { $0.markup.marks = [redRect] }
        session.editComment { $0.comment = "A note" }

        #expect(store.shots[id]?.markup.marks == [redRect])
        #expect(store.shots[id]?.comment == "A note")
        #expect(session.isCommentUndoTop)
        #expect(session.undoManager.undoActionName == "Comment")

        // Undoing the typing leaves the Markup step on top: `⌘Z` under a crop box stops here.
        session.undoManager.undo()
        #expect(store.shots[id]?.comment.isEmpty == true)
        #expect(store.shots[id]?.markup.marks == [redRect])
        #expect(session.isCommentUndoTop == false)
        #expect(session.isCommentRedoTop)
        #expect(session.undoManager.redoActionName == "Comment")

        // A Markup step is not a Comment step forwards or backwards.
        session.undoManager.undo()
        #expect(session.isCommentUndoTop == false)
        #expect(session.isCommentRedoTop == false)

        // Redo mirrors it: the Markup comes back first, and the Comment is the step above it.
        session.undoManager.redo()
        #expect(store.shots[id]?.markup.marks == [redRect])
        #expect(session.isCommentUndoTop == false)
        #expect(session.isCommentRedoTop)
        session.undoManager.redo()
        #expect(store.shots[id]?.comment == "A note")
        #expect(session.isCommentUndoTop)
        #expect(session.isCommentRedoTop == false)
    }

    @Test func anEditThatChangesNothingIsNotAStep() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try savedShot(in: root)
        let session = EditSession(shot: id, store: try Store(root: root))

        session.edit { $0.comment = "" }

        #expect(session.undoManager.canUndo == false)
    }

    // MARK: - Re-capture

    /// A saved Shot with a white capture, a Comment, a crop and one mark on it.
    private func editedShot(in root: URL) throws -> Shot.ID {
        try writeShot(
            in: root,
            pixelSize: CGSize(width: 40, height: 30),
            scale: 1,
            crop: CGRect(x: 2, y: 2, width: 10, height: 10),
            marks: [rectMark(CGRect(x: 4, y: 4, width: 6, height: 6))],
            comment: "Keep me",
            original: try whitePNG(CGSize(width: 40, height: 30))
        )
    }

    @Test func recaptureReplacesTheImageAndClearsMarkupAndCrop() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try editedShot(in: root)
        let store = try Store(root: root)
        let session = EditSession(shot: id, store: store)
        let fresh = try twoTonePNG(CGSize(width: 20, height: 10), top: (0, 0.48, 1), bottom: (0, 0.48, 1))

        try session.recapture(png: fresh, pixelSize: CGSize(width: 20, height: 10), scale: 2)

        let shot = try #require(store.shots[id])
        #expect(shot.original != "original.png")
        #expect(shot.original.hasPrefix("original-"))
        #expect(try Data(contentsOf: shotFolder(root, id).appending(path: shot.original)) == fresh)
        #expect(shot.pixelSize == CGSize(width: 20, height: 10))
        #expect(shot.scale == 2)
        #expect(shot.crop == nil)
        #expect(shot.markup.marks.isEmpty)
        // The Comment and the Shot's place in its Slot are kept.
        #expect(shot.comment == "Keep me")
        #expect(store.library.slots[0].shots == [id])
        // The image the Shot no longer points at waits for the session to end.
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, id).appending(path: "original.png").path))
    }

    @Test func undoingARecaptureBringsTheOldImageMarkupAndCropBack() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try editedShot(in: root)
        let store = try Store(root: root)
        let session = EditSession(shot: id, store: store)
        let fresh = try twoTonePNG(CGSize(width: 20, height: 10), top: (0, 0.48, 1), bottom: (0, 0.48, 1))

        try session.recapture(png: fresh, pixelSize: CGSize(width: 20, height: 10), scale: 2)
        let recaptured = try #require(store.shots[id])

        session.undoManager.undo()

        let restored = try #require(store.shots[id])
        #expect(restored.original == "original.png")
        #expect(restored.pixelSize == CGSize(width: 40, height: 30))
        #expect(restored.scale == 1)
        #expect(restored.crop == CGRect(x: 2, y: 2, width: 10, height: 10))
        #expect(restored.markup.marks.count == 1)
        #expect(restored.comment == "Keep me")

        session.undoManager.redo()
        #expect(store.shots[id] == recaptured)
    }

    /// Re-capture is for a saved Shot: a pending one is refused, and nothing is written for it.
    @Test func aPendingShotIsNotRecaptured() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let size = CGSize(width: 20, height: 20)
        let pending = try store.addCapturedShot(png: try whitePNG(size), pixelSize: size, scale: 1)
        let session = EditSession(shot: pending, store: store)
        let before = try #require(store.shots[pending])
        let fresh = try twoTonePNG(CGSize(width: 20, height: 10), top: (0, 0.48, 1), bottom: (0, 0.48, 1))

        #expect(throws: EditError.recaptureNeedsSavedShot(pending)) {
            try session.recapture(png: fresh, pixelSize: CGSize(width: 20, height: 10), scale: 2)
        }

        // The Shot is untouched, no image was written for it, and it is not an undo step.
        #expect(store.shots[pending] == before)
        #expect(session.undoManager.canUndo == false)
        let files = try FileManager.default.contentsOfDirectory(atPath: shotFolder(root, pending).path)
        #expect(files.contains { $0.hasPrefix("original-") } == false)
    }

    @Test func theChipShowsOnlyWhileRecaptureIsTheLastChange() async throws {        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try savedShot(in: root)
        let store = try Store(root: root)
        let session = EditSession(shot: id, store: store)
        let fresh = try twoTonePNG(CGSize(width: 20, height: 10), top: (0, 0.48, 1), bottom: (0, 0.48, 1))

        #expect(session.isRecaptured == false)
        session.edit { $0.comment = "A note" }
        #expect(session.isRecaptured == false)

        try session.recapture(png: fresh, pixelSize: CGSize(width: 20, height: 10), scale: 2)
        #expect(session.isRecaptured)

        // A later change is the last one now.
        session.edit { $0.comment = "Another note" }
        #expect(session.isRecaptured == false)

        // Undoing that change makes the Re-capture the last one again, and `⌘Z` from there
        // undoes the Re-capture itself.
        session.undoManager.undo()
        #expect(session.isRecaptured)
        session.undoManager.undo()
        #expect(session.isRecaptured == false)
        #expect(store.shots[id]?.original == "original.png")
    }

    // MARK: - The session's end

    /// The names of the Shot's own image files in its folder. The `flattened.png` cache is not one,
    /// and neither is the scratch file its atomic write leaves beside it for a moment.
    private func originals(in root: URL, _ id: Shot.ID) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: shotFolder(root, id).path)
            .filter { $0 != "shot.json" && $0.hasPrefix(Storage.flattenedName) == false }
            .sorted()
    }

    /// A cache render writes `flattened.png` with an atomic write, so Foundation's scratch file for
    /// it (`flattened.png.sb-…`) sits in the Shot's folder for a moment. It is not a Shot's original.
    @Test func aCacheWriteInFlightIsNotAShotOriginal() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try savedShot(in: root)
        try Data("cache on its way".utf8).write(
            to: shotFolder(root, id).appending(path: "\(Storage.flattenedName).sb-11ef908f-R3R79m")
        )

        #expect(try originals(in: root, id) == ["original.png"])
    }

    @Test func theEndKeepsTheReferencedImageAndDeletesTheOther() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try editedShot(in: root)
        let store = try Store(root: root)
        let session = EditSession(shot: id, store: store)
        let fresh = try twoTonePNG(CGSize(width: 20, height: 10), top: (0, 0.48, 1), bottom: (0, 0.48, 1))
        try session.recapture(png: fresh, pixelSize: CGSize(width: 20, height: 10), scale: 2)

        // During the session the old image is still there, so undo can bring it back.
        #expect(try originals(in: root, id).count == 2)

        try await session.end(.done(intoSlot: 1))

        let shot = try #require(store.shots[id])
        #expect(try originals(in: root, id) == [shot.original])
        #expect(try shotOnDisk(root, id)["original"] as? String == shot.original)
        // The stack is gone: Done is not undoable.
        #expect(session.undoManager.canUndo == false)
    }

    @Test func anUndoneRecaptureLeavesTheOldImageAtTheEnd() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try editedShot(in: root)
        let store = try Store(root: root)
        let session = EditSession(shot: id, store: store)
        let fresh = try twoTonePNG(CGSize(width: 20, height: 10), top: (0, 0.48, 1), bottom: (0, 0.48, 1))
        try session.recapture(png: fresh, pixelSize: CGSize(width: 20, height: 10), scale: 2)
        session.undoManager.undo()

        try await session.end(.done(intoSlot: 1))

        #expect(try originals(in: root, id) == ["original.png"])
        #expect(try shotOnDisk(root, id)["original"] as? String == "original.png")
        #expect(store.shots[id]?.original == "original.png")
    }

    @Test func doneFilesANewShotIntoThePickedSlot() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let id = try store.addCapturedShot(
            png: try whitePNG(CGSize(width: 40, height: 30)),
            pixelSize: CGSize(width: 40, height: 30),
            scale: 1
        )
        let session = EditSession(shot: id, store: store)
        session.edit { $0.comment = "Filed" }

        try await session.end(.done(intoSlot: 3))

        #expect(store.library.pendingShot == nil)
        #expect(store.library.currentSlot == 3)
        #expect(store.library.slots[2].shots == [id])
        // The Comment was written by the session's flush, before the Shot was filed.
        #expect(try shotOnDisk(root, id)["comment"] as? String == "Filed")
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, id).path))
    }

    @Test func discardLosesANewShotWholeFolderAndKeepsASavedShot() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let pending = try store.addCapturedShot(
            png: try whitePNG(CGSize(width: 40, height: 30)),
            pixelSize: CGSize(width: 40, height: 30),
            scale: 1
        )
        try await EditSession(shot: pending, store: store).end(.discard)

        #expect(store.shots[pending] == nil)
        #expect(store.library.pendingShot == nil)
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, pending).path) == false)

        // A saved Shot is not a pending one: Discard leaves it and its image alone.
        let id = try editedShot(in: root)
        let session = EditSession(shot: id, store: try Store(root: root))
        try await session.end(.discard)

        #expect(try originals(in: root, id) == ["original.png"])
    }
}
