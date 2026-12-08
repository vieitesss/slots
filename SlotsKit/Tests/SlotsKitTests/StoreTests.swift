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

    @Test func filingAppendsIntoTheSlotAndMakesItCurrent() throws {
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
        #expect(slots[2]["shots"] as? [String] == [first.uuidString, second.uuidString])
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
        #expect(reloaded.library.slots[0].shots == [first, second])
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
}
