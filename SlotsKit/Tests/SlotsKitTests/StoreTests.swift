import CoreGraphics
import Foundation
import SlotsKit
import Testing

/// A fresh temporary Application Support root; the test removes it with `defer`.
func makeRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appending(path: "SlotsKitTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

func removeRoot(_ root: URL) {
    try? FileManager.default.removeItem(at: root)
}

/// The bytes Slots would capture: a PNG is opaque here, so any marker will do.
let capturedPNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00])

func shotFolder(_ root: URL, _ id: Shot.ID) -> URL {
    root.appending(path: "Shots/\(id.uuidString.lowercased())", directoryHint: .isDirectory)
}

/// `library.json` as it is on disk, read without the app's own types.
func libraryOnDisk(_ root: URL) throws -> [String: Any] {
    let data = try Data(contentsOf: root.appending(path: "library.json"))
    return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

/// One `shot.json` as it is on disk, read without the app's own types.
func shotOnDisk(_ root: URL, _ id: Shot.ID) throws -> [String: Any] {
    let data = try Data(contentsOf: shotFolder(root, id).appending(path: "shot.json"))
    return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

@Suite(.serialized)
@MainActor
struct StoreTests {
    @Test func firstRunStartsFromFiveSlotsWithSlotOneCurrent() throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)

        #expect(store.library.slots.count == 5)
        #expect(store.library.currentSlot == 1)
        #expect(store.library.pendingShot == nil)
        let library = try libraryOnDisk(root)
        #expect(library["version"] as? Int == 1)
        #expect(try #require(library["slots"] as? [[String: Any]]).count == 5)
    }

    @Test func addWritesThePendingShotFolderAndFile() throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let id = try store.addCapturedShot(
            png: capturedPNG,
            pixelSize: CGSize(width: 800, height: 600),
            scale: 2
        )

        let folder = shotFolder(root, id)
        #expect(try Data(contentsOf: folder.appending(path: "original.png")) == capturedPNG)

        let shot = try shotOnDisk(root, id)
        #expect(shot["version"] as? Int == 1)
        #expect(shot["pixelSize"] as? [Double] == [800, 600])
        #expect(shot["scale"] as? Double == 2)

        let library = try libraryOnDisk(root)
        #expect(library["pendingShot"] as? String == id.uuidString)
        #expect(library["currentSlot"] as? Int == 1)
        let slots = try #require(library["slots"] as? [[String: Any]])
        #expect(slots.count == 5)
        #expect(slots.allSatisfy { ($0["shots"] as? [String])?.isEmpty == true })
    }

    @Test func pendingShotSurvivesACrashAndIsFiledIntoTheCurrentSlot() throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try Store(root: root).addCapturedShot(
            png: capturedPNG,
            pixelSize: CGSize(width: 800, height: 600),
            scale: 2
        )

        // The crash: the first store is dropped while the Shot is still pending.
        let reloaded = try Store(root: root)

        let library = try libraryOnDisk(root)
        #expect(library["pendingShot"] == nil)
        let slots = try #require(library["slots"] as? [[String: Any]])
        #expect(slots[0]["shots"] as? [String] == [id.uuidString])
        #expect(library["currentSlot"] as? Int == 1)
        #expect(reloaded.shots[id]?.pixelSize == CGSize(width: 800, height: 600))
    }

    @Test func filingPutsTheShotFirstInTheSlotAndMakesItCurrent() throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let first = try store.addCapturedShot(png: capturedPNG, pixelSize: CGSize(width: 8, height: 6), scale: 1)
        try store.filePendingShot(into: 3)

        var library = try libraryOnDisk(root)
        var slots = try #require(library["slots"] as? [[String: Any]])
        #expect(library["currentSlot"] as? Int == 3)
        #expect(library["pendingShot"] == nil)
        #expect(slots[2]["shots"] as? [String] == [first.uuidString])

        let second = try store.addCapturedShot(png: capturedPNG, pixelSize: CGSize(width: 8, height: 6), scale: 1)
        try store.filePendingShot()

        library = try libraryOnDisk(root)
        slots = try #require(library["slots"] as? [[String: Any]])
        #expect(library["currentSlot"] as? Int == 3)
        // The newest Shot is the top of the stack, so it goes first, not last.
        #expect(slots[2]["shots"] as? [String] == [second.uuidString, first.uuidString])
        // Filing is not a delete: both Shot folders stay.
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, first).path))
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, second).path))
    }

    @Test func aSecondCaptureFilesTheEarlierPendingShotAtOnce() throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let first = try store.addCapturedShot(png: capturedPNG, pixelSize: CGSize(width: 8, height: 6), scale: 1)
        let second = try store.addCapturedShot(png: capturedPNG, pixelSize: CGSize(width: 8, height: 6), scale: 1)

        // The earlier Shot is filed into the Current Slot by the same write that records the new one.
        let library = try libraryOnDisk(root)
        #expect(library["pendingShot"] as? String == second.uuidString)
        let slots = try #require(library["slots"] as? [[String: Any]])
        #expect(slots[0]["shots"] as? [String] == [first.uuidString])

        // Filing, not discarding: both Shots survive a reload, which files the new pending Shot too.
        let reloaded = try Store(root: root)
        #expect(reloaded.library.slots[0].shots == [second, first])
        #expect(reloaded.shots[first] != nil)
        #expect(reloaded.shots[second] != nil)
    }

    @Test func discardDeletesThePendingShotFolder() throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let id = try store.addCapturedShot(png: capturedPNG, pixelSize: CGSize(width: 8, height: 6), scale: 1)
        try store.discardPendingShot()

        #expect(FileManager.default.fileExists(atPath: shotFolder(root, id).path) == false)
        #expect(store.shots[id] == nil)
        let library = try libraryOnDisk(root)
        #expect(library["pendingShot"] == nil)
        let slots = try #require(library["slots"] as? [[String: Any]])
        #expect(slots.allSatisfy { ($0["shots"] as? [String])?.isEmpty == true })
    }

    @Test func theShotFolderIsCompleteBeforeLibraryPointsAtIt() throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let shotsDirectory = root.appending(path: "Shots", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: shotsDirectory, withIntermediateDirectories: true)
        let libraryBefore = try Data(contentsOf: root.appending(path: "library.json"))

        // A crash between the two writes, faked by making `library.json` unwritable.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path) }
        #expect(throws: (any Error).self) {
            try store.addCapturedShot(png: capturedPNG, pixelSize: CGSize(width: 8, height: 6), scale: 1)
        }

        let written = try FileManager.default.contentsOfDirectory(atPath: shotsDirectory.path)
        let folder = try #require(written.first)
        #expect(written.count == 1)
        let contents = try FileManager.default.contentsOfDirectory(
            atPath: shotsDirectory.appending(path: folder).path
        )
        #expect(contents.sorted() == ["original.png", "shot.json"])
        // The index never saw the half-finished Shot.
        #expect(try Data(contentsOf: root.appending(path: "library.json")) == libraryBefore)
        #expect(store.library.pendingShot == nil)
    }

    @Test func aShotWhoseFolderIsGoneLeavesItsSlot() throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let kept = try store.addCapturedShot(png: capturedPNG, pixelSize: CGSize(width: 8, height: 6), scale: 1)
        try store.filePendingShot()
        let gone = try store.addCapturedShot(png: capturedPNG, pixelSize: CGSize(width: 8, height: 6), scale: 1)
        try store.filePendingShot()

        try FileManager.default.removeItem(at: shotFolder(root, gone))

        let reloaded = try Store(root: root)

        // The Slot and the index on disk drop only the Shot the folder is gone for.
        #expect(reloaded.library.slots[0].shots == [kept])
        let library = try libraryOnDisk(root)
        let slots = try #require(library["slots"] as? [[String: Any]])
        #expect(slots[0]["shots"] as? [String] == [kept.uuidString])
        // The Store holds every Shot its index references, and only those.
        #expect(Set(reloaded.library.shotIDs) == Set(reloaded.shots.keys))
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, kept).path))
    }

    @Test func olderLibraryAndShotFilesMigrateOnLoad() throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let folder = shotFolder(root, id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try capturedPNG.write(to: folder.appending(path: "original.png"))
        // v0: no Markup, no Comment.
        try Data(
            """
            {
              "version": 0,
              "id": "\(id.uuidString)",
              "captured": "2026-01-02T03:04:05Z",
              "original": "original.png",
              "pixelSize": [800, 600],
              "scale": 2
            }
            """.utf8
        ).write(to: folder.appending(path: "shot.json"))
        // v0: no pending Shot.
        try Data(
            """
            {
              "version": 0,
              "currentSlot": 2,
              "slots": [
                {"shots": []},
                {"shots": ["\(id.uuidString)"]},
                {"shots": []},
                {"shots": []},
                {"shots": []}
              ]
            }
            """.utf8
        ).write(to: root.appending(path: "library.json"))

        let store = try Store(root: root)

        #expect(store.library.currentSlot == 2)
        #expect(store.library.pendingShot == nil)
        #expect(store.library.slots[1].shots == [id])
        let shot = try #require(store.shots[id])
        #expect(shot.markup.marks.isEmpty)
        #expect(shot.comment.isEmpty)
        #expect(shot.pixelSize == CGSize(width: 800, height: 600))
    }

    @Test func aTextMarkKeepsItsOwnFontSize() throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = UUID(uuidString: "12345678-90AB-CDEF-1234-567890ABCDEF")!
        let folder = shotFolder(root, id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try capturedPNG.write(to: folder.appending(path: "original.png"))
        // The text handle scales the font, so the size is the mark's own, not the Weight's.
        try Data(
            """
            {
              "version": 1,
              "id": "\(id.uuidString)",
              "captured": "2026-01-02T03:04:05Z",
              "original": "original.png",
              "pixelSize": [800, 600],
              "scale": 2,
              "markup": {
                "marks": [
                  {
                    "id": "11111111-2222-3333-4444-555555555555",
                    "kind": {"text": {"text": "Hello", "frame": [[10, 20], [120, 40]], "fontSize": 37.5}},
                    "style": {"ink": "red", "weight": "medium", "filled": false, "zoom": 2}
                  }
                ]
              },
              "comment": ""
            }
            """.utf8
        ).write(to: folder.appending(path: "shot.json"))
        try Data(
            """
            {
              "version": 1,
              "currentSlot": 1,
              "slots": [
                {"shots": ["\(id.uuidString)"]},
                {"shots": []},
                {"shots": []},
                {"shots": []},
                {"shots": []}
              ]
            }
            """.utf8
        ).write(to: root.appending(path: "library.json"))

        let store = try Store(root: root)

        let shot = try #require(store.shots[id])
        #expect(
            shot.markup.marks.map(\.kind)
                == [.text(text: "Hello", frame: CGRect(x: 10, y: 20, width: 120, height: 40), fontSize: 37.5)]
        )
    }

    @Test func anInvalidLibraryIsRefusedAndLeftUntouched() throws {
        // A Current Slot outside 1...5 must not trap while a pending Shot waits to be filed.
        let crashRoot = try makeRoot()
        defer { removeRoot(crashRoot) }
        let pending = try Store(root: crashRoot).addCapturedShot(
            png: capturedPNG,
            pixelSize: CGSize(width: 8, height: 6),
            scale: 1
        )
        let badCurrentSlot = Data(
            """
            {
              "version": 1,
              "currentSlot": 99,
              "pendingShot": "\(pending.uuidString)",
              "slots": [
                {"shots": []},
                {"shots": []},
                {"shots": []},
                {"shots": []},
                {"shots": []}
              ]
            }
            """.utf8
        )
        try badCurrentSlot.write(to: crashRoot.appending(path: "library.json"))

        #expect(throws: StorageError.currentSlotOutOfRange(found: 99)) {
            try Store(root: crashRoot)
        }
        #expect(try Data(contentsOf: crashRoot.appending(path: "library.json")) == badCurrentSlot)

        // There are always five Slots, whatever the file says.
        let root = try makeRoot()
        defer { removeRoot(root) }
        let badSlotCount = Data(
            """
            {
              "version": 1,
              "currentSlot": 1,
              "slots": [
                {"shots": []},
                {"shots": []}
              ]
            }
            """.utf8
        )
        try badSlotCount.write(to: root.appending(path: "library.json"))

        #expect(throws: StorageError.wrongSlotCount(found: 2)) {
            try Store(root: root)
        }
        #expect(try Data(contentsOf: root.appending(path: "library.json")) == badSlotCount)
    }

    @Test func aNewerLibraryIsRefusedAndLeftUntouched() throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let libraryURL = root.appending(path: "library.json")
        let newer = Data(
            """
            {
              "version": 99,
              "currentSlot": 1,
              "slots": [
                {"shots": []},
                {"shots": []},
                {"shots": []},
                {"shots": []},
                {"shots": []}
              ]
            }
            """.utf8
        )
        try newer.write(to: libraryURL)

        #expect(throws: StorageError.unsupportedVersion(file: "library.json", found: 99)) {
            try Store(root: root)
        }
        #expect(try Data(contentsOf: libraryURL) == newer)
    }

    @Test func aNewerShotIsRefusedAndLeftUntouched() throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        let folder = shotFolder(root, id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try capturedPNG.write(to: folder.appending(path: "original.png"))
        let shotURL = folder.appending(path: "shot.json")
        let newerShot = Data(
            """
            {
              "version": 99,
              "id": "\(id.uuidString)",
              "captured": "2026-01-02T03:04:05Z",
              "original": "original.png",
              "pixelSize": [800, 600],
              "scale": 2
            }
            """.utf8
        )
        try newerShot.write(to: shotURL)
        let libraryURL = root.appending(path: "library.json")
        let library = Data(
            """
            {
              "version": 1,
              "currentSlot": 1,
              "slots": [
                {"shots": ["\(id.uuidString)"]},
                {"shots": []},
                {"shots": []},
                {"shots": []},
                {"shots": []}
              ]
            }
            """.utf8
        )
        try library.write(to: libraryURL)

        #expect(throws: StorageError.unsupportedVersion(file: "shot.json", found: 99)) {
            try Store(root: root)
        }
        #expect(try Data(contentsOf: shotURL) == newerShot)
        #expect(try Data(contentsOf: libraryURL) == library)
    }

    /// One `slots` entry of `library.json` as it is on disk.
    private func slotsOnDisk(_ root: URL) throws -> [[String: Any]] {
        try #require(try libraryOnDisk(root)["slots"] as? [[String: Any]])
    }

    /// Files a freshly captured Shot into `slotNumber`, which makes it current.
    @discardableResult
    private func capture(_ store: Store, into slotNumber: Int = 1) throws -> Shot.ID {
        let id = try store.addCapturedShot(
            png: capturedPNG,
            pixelSize: CGSize(width: 8, height: 6),
            scale: 1
        )
        try store.filePendingShot(into: slotNumber)
        return id
    }

    @Test func movingAShotPutsItInTheTargetSlotAndKeepsTheCurrentSlot() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let moved = try capture(store)
        let kept = try capture(store)
        await store.viewSlot(3)
        let shotFile = try Data(contentsOf: shotFolder(root, moved).appending(path: "shot.json"))

        await store.moveShot(moved, to: 5)

        #expect(store.library.currentSlot == 3)
        #expect(store.library.slots[4].shots == [moved])
        #expect(store.library.slots[0].shots == [kept])

        try await store.flush()
        let slots = try slotsOnDisk(root)
        #expect(slots[4]["shots"] as? [String] == [moved.uuidString])
        #expect(slots[0]["shots"] as? [String] == [kept.uuidString])
        #expect(try libraryOnDisk(root)["currentSlot"] as? Int == 3)
        // Only the index changed: the folders never move and no Shot file is rewritten.
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, moved).path))
        #expect(try Data(contentsOf: shotFolder(root, moved).appending(path: "shot.json")) == shotFile)
    }

    @Test func movingAShotPutsItFirstInTheTargetSlot() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let first = try capture(store, into: 5)
        let second = try capture(store, into: 5)
        let moved = try capture(store)

        await store.moveShot(moved, to: 5)

        // The top of the target Slot, ahead of the Shots already there.
        #expect(store.library.slots[4].shots == [moved, second, first])
        try await store.flush()
        #expect(try slotsOnDisk(root)[4]["shots"] as? [String] == [moved, second, first].map(\.uuidString))
    }

    @Test func reorderingMovesAShotWithinItsSlotOnly() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let first = try capture(store)
        let second = try capture(store)
        let third = try capture(store)

        // Each capture lands on the top of the stack, so the Slot runs newest first.
        #expect(store.library.slots[0].shots == [third, second, first])

        // ⌘↑ on the Shot at the bottom of the stack.
        await store.reorderShot(first, by: -1)
        #expect(store.library.slots[0].shots == [third, first, second])

        // A drag to the bottom, then ⌘↓ on a Shot already at the bottom.
        await store.reorderShot(third, to: 2)
        #expect(store.library.slots[0].shots == [first, second, third])
        await store.reorderShot(third, by: 1)
        #expect(store.library.slots[0].shots == [first, second, third])

        #expect(store.library.currentSlot == 1)
        try await store.flush()
        let slots = try slotsOnDisk(root)
        #expect(slots[0]["shots"] as? [String] == [first, second, third].map(\.uuidString))
    }

    /// The rule a quick stack reorder leans on: each drop lands the dragged Shot at its target in
    /// the order the Store holds when it applies the move, so a sequence of drops lands one after
    /// another and only a sequence whose end differs from its start proves they all landed.
    ///
    /// Ten alternating moves restore the order they began with, which proves nothing; these three
    /// targets were picked at the moment of each drop, as the panel's stack showed them, and the
    /// order they leave is not the order they started from.
    @Test func quickReordersLeaveAnOrderTheStartDoesNot() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let a = try capture(store)
        let b = try capture(store)
        let c = try capture(store)
        let d = try capture(store)
        // Each capture lands on the top of the stack.
        #expect(store.library.slots[0].shots == [d, c, b, a])

        // Drop `d` two places down, `b` to the bottom, and `c` one place down.
        await store.reorderShot(d, to: 2)
        #expect(store.library.slots[0].shots == [c, b, d, a])
        await store.reorderShot(b, to: 3)
        #expect(store.library.slots[0].shots == [c, d, a, b])
        await store.reorderShot(c, to: 1)
        #expect(store.library.slots[0].shots == [d, c, a, b])

        // An order the start does not share, and every Shot still in it.
        #expect(store.library.slots[0].shots != [d, c, b, a])
        #expect(Set(store.library.slots[0].shots) == [a, b, c, d])

        try await store.flush()
        #expect(try slotsOnDisk(root)[0]["shots"] as? [String] == [d, c, a, b].map(\.uuidString))
    }

    @Test func viewingASlotMakesItTheCurrentSlot() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        await store.viewSlot(4)

        #expect(store.library.currentSlot == 4)
        try await store.flush()
        #expect(try libraryOnDisk(root)["currentSlot"] as? Int == 4)
    }

    @Test func renamingATrimsItAndAnEmptyNameGoesBackToTheDefault() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root, debounce: .seconds(60))
        await store.renameSlot(2, to: "  Login bug \n")

        #expect(store.library.slots[1].name == "Login bug")
        try await store.flush()
        #expect(try slotsOnDisk(root)[1]["name"] as? String == "Login bug")

        await store.renameSlot(2, to: "   ")
        #expect(store.library.slots[1].name == nil)
        try await store.flush()
        #expect(try slotsOnDisk(root)[1]["name"] == nil)
    }

    @Test func aSlotEditWaitsForTheDebounceAndFlushWritesIt() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root, debounce: .seconds(60))
        await store.renameSlot(1, to: "Login bug")

        // The edit is in memory at once; the file waits for the debounce to be over.
        #expect(store.library.slots[0].name == "Login bug")
        #expect(try slotsOnDisk(root)[0]["name"] == nil)

        try await store.flush()
        #expect(try slotsOnDisk(root)[0]["name"] as? String == "Login bug")
    }

    @Test func anEditWritesItselfOnceTheDebounceIsOver() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root, debounce: .milliseconds(50))
        await store.renameSlot(1, to: "Login bug")
        #expect(try slotsOnDisk(root)[0]["name"] == nil)

        // No `flush()`: the writer's own timer puts it on disk.
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while ContinuousClock.now < deadline, try slotsOnDisk(root)[0]["name"] == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(try slotsOnDisk(root)[0]["name"] as? String == "Login bug")
    }

    @Test func anEditWaitingForTheDebounceIsNotOvertaken() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root, debounce: .seconds(60))
        let deleted = try capture(store)
        let kept = try capture(store)

        // A rename waits in the writer while a delete writes `library.json` at once:
        // the late write must still carry the delete.
        await store.renameSlot(1, to: "Login bug")
        try store.deleteShot(deleted)
        try await store.flush()

        let slots = try slotsOnDisk(root)
        #expect(slots[0]["shots"] as? [String] == [kept.uuidString])
        #expect(slots[0]["name"] as? String == "Login bug")
    }

    @Test func aDeleteLeavesTheLibraryAtOnceAndTheFolderUntilItIsFinalised() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let deleted = try capture(store)
        let kept = try capture(store)

        try store.deleteShot(deleted)

        // At once, with no debounce to wait for.
        #expect(try slotsOnDisk(root)[0]["shots"] as? [String] == [kept.uuidString])
        #expect(store.library.slots[0].shots == [kept])
        #expect(store.shots[deleted] == nil)
        // The folder stays while the toast could still bring the Shot back.
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, deleted).path))

        try store.undoDelete(deleted)
        #expect(store.library.slots[0].shots == [kept, deleted])
        #expect(store.shots[deleted]?.pixelSize == CGSize(width: 8, height: 6))
        #expect(try slotsOnDisk(root)[0]["shots"] as? [String] == [kept, deleted].map(\.uuidString))

        // The toast is gone: so is the folder.
        try store.deleteShot(kept)
        try store.finalizeDelete(kept)
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, kept).path) == false)
        #expect(try slotsOnDisk(root)[0]["shots"] as? [String] == [deleted.uuidString])
    }

    @Test func aFlushWhileTheToastIsUpLeavesTheDeletedShotsFolderAndItsUndo() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let deleted = try capture(store)
        let kept = try capture(store)

        try store.deleteShot(deleted)
        // Done or close flushes the pending writes; the toast is still up, so the folder stays.
        try await store.flush()
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, deleted).path))

        try store.undoDelete(deleted)
        #expect(store.library.slots[0].shots == [kept, deleted])
        #expect(store.shots[deleted] != nil)

        // A quit writes what is waiting and finalises the delete still undoable.
        try store.deleteShot(deleted)
        try await store.flushForQuit()
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, deleted).path) == false)
    }

    @Test func severalDeletesStayUndoableAndAFlushOnQuitFinalisesThem() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let first = try capture(store)
        let second = try capture(store)
        let third = try capture(store)

        try store.deleteShot(first)
        try store.deleteShot(third)
        #expect(store.library.slots[0].shots == [second])

        // Each Shot comes back where it sat in the newest-first order.
        try store.undoDelete(third)
        #expect(store.library.slots[0].shots == [third, second])
        try store.undoDelete(first)
        #expect(store.library.slots[0].shots == [third, second, first])

        // A quit: the pending writes land and the undo still open is finalised.
        try store.deleteShot(second)
        try await store.flushForQuit()
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, second).path) == false)

        let reloaded = try Store(root: root)
        #expect(reloaded.library.slots[0].shots == [third, first])
        #expect(Set(reloaded.library.shotIDs) == Set(reloaded.shots.keys))
    }

    @Test func clearingASlotEmptiesItDeletesItsFoldersAndKeepsTheCurrentSlot() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let cleared = try capture(store, into: 2)
        let alsoCleared = try capture(store, into: 2)
        let kept = try capture(store, into: 3)
        await store.renameSlot(2, to: "Login bug")
        await store.viewSlot(4)

        try store.clearSlot(2)

        #expect(store.library.slots[1] == Slot())
        #expect(store.library.currentSlot == 4)
        #expect(store.shots[cleared] == nil)
        #expect(store.shots[alsoCleared] == nil)
        #expect(store.shots[kept] != nil)
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, cleared).path) == false)
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, alsoCleared).path) == false)
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, kept).path))

        try await store.flush()
        let slots = try slotsOnDisk(root)
        #expect(slots[1]["name"] == nil)
        #expect(slots[1]["shots"] as? [String] == [])
        #expect(slots[2]["shots"] as? [String] == [kept.uuidString])
        #expect(try libraryOnDisk(root)["currentSlot"] as? Int == 4)
    }

    @Test func clearingAnEmptyNamedSlotResetsItsName() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root, debounce: .seconds(60))
        await store.renameSlot(2, to: "Login bug")
        try await store.flush()

        // No Shots to delete, but the name still goes back to the default.
        try store.clearSlot(2)

        #expect(store.library.slots[1] == Slot())
        #expect(try slotsOnDisk(root)[1]["name"] == nil)
    }

    @Test func launchCleanupRemovesUnreferencedFoldersAndImages() throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let store = try Store(root: root)
        let kept = try capture(store)
        let folder = shotFolder(root, kept)
        // A cache and an abandoned original: nothing in `shot.json` names them.
        try capturedPNG.write(to: folder.appending(path: "flattened.png"))
        try capturedPNG.write(to: folder.appending(path: "original-abandoned.png"))
        // A folder the index no longer references, as a delete cut short by a quit leaves.
        let orphan = shotFolder(root, UUID())
        try FileManager.default.createDirectory(at: orphan, withIntermediateDirectories: true)
        try capturedPNG.write(to: orphan.appending(path: "original.png"))
        // A Shot still pending: the index references it, so its folder is kept.
        let pending = try store.addCapturedShot(
            png: capturedPNG,
            pixelSize: CGSize(width: 8, height: 6),
            scale: 1
        )

        _ = try Store(root: root)

        #expect(FileManager.default.fileExists(atPath: orphan.path) == false)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "original-abandoned.png").path) == false)
        // The `flattened.png` cache is regenerable, not abandoned: it survives a launch.
        #expect(try Data(contentsOf: folder.appending(path: "flattened.png")) == capturedPNG)
        // What `shot.json` references stays.
        #expect(try Data(contentsOf: folder.appending(path: "original.png")) == capturedPNG)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "shot.json").path))
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, pending).appending(path: "original.png").path))
    }
}
