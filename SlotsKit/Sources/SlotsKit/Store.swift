import CoreGraphics
import Foundation
import Observation

/// The only writer of the Slots files, and the in-memory library every view reads.
///
/// It holds the `Library` index and every `Shot` it references. The editor and
/// the palette edit these Shots directly, with no draft copies.
@MainActor
@Observable
public final class Store {
    /// `~/Library/Application Support/io.github.vieitesss.Slots` unless a root is given.
    public static var defaultRoot: URL {
        URL.applicationSupportDirectory.appending(
            path: "io.github.vieitesss.Slots",
            directoryHint: .isDirectory
        )
    }

    public private(set) var library: Library
    /// Every Shot the library references, by id.
    public private(set) var shots: [Shot.ID: Shot]

    @ObservationIgnored private let storage: Storage

    public init(root: URL? = nil) throws {
        let storage = Storage(root: root ?? Store.defaultRoot)
        var library: Library
        if let onDisk = try storage.loadLibrary() {
            library = onDisk
        } else {
            // A first run starts from five empty Slots, Slot 1 current.
            library = .firstRun
            try storage.save(library)
        }
        var shots: [Shot.ID: Shot] = [:]
        for id in library.shotIDs {
            if let shot = try storage.loadShot(id) {
                shots[id] = shot
            }
        }

        self.storage = storage
        self.library = library
        self.shots = shots

        // A Shot captured before a crash is still pending; file it into the Current Slot.
        if let pending = library.pendingShot {
            if shots[pending] == nil {
                // Nothing on disk to file, so the entry is stale.
                library.pendingShot = nil
                try commit(library)
            } else {
                try filePendingShot()
            }
        }
    }

    /// Writes the captured image as the pending Shot, to be filed or discarded from the Preview.
    @discardableResult
    public func addCapturedShot(
        png: Data,
        pixelSize: CGSize,
        scale: CGFloat,
        captured: Date = .now
    ) throws -> Shot.ID {
        let shot = Shot(
            captured: captured,
            original: Storage.originalName,
            pixelSize: pixelSize,
            scale: scale
        )
        // The Shot's folder is complete before `library.json` references it.
        try storage.createShot(shot, originalPNG: png)

        var next = library
        next.pendingShot = shot.id
        try commit(next)
        shots[shot.id] = shot
        return shot.id
    }

    /// Files the pending Shot into the Current Slot.
    public func filePendingShot() throws {
        try filePendingShot(into: library.currentSlot)
    }

    /// Files the pending Shot into the given Slot, 1 through 5, and makes it current.
    public func filePendingShot(into slotNumber: Int) throws {
        guard let pending = library.pendingShot else { return }
        precondition(
            library.slots.indices.contains(slotNumber - 1),
            "Slot numbers run from 1 to \(Library.slotCount)"
        )

        var next = library
        next.slots[slotNumber - 1].shots.append(pending)
        next.currentSlot = slotNumber
        next.pendingShot = nil
        try commit(next)
    }

    /// Discards the pending Shot and deletes its folder. Only Discard loses a Shot.
    public func discardPendingShot() throws {
        guard let pending = library.pendingShot else { return }
        try storage.deleteShot(pending)

        var next = library
        next.pendingShot = nil
        try commit(next)
        shots[pending] = nil
    }

    private func commit(_ next: Library) throws {
        try storage.save(next)
        library = next
    }
}
