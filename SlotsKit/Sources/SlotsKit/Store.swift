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

    @ObservationIgnored let storage: Storage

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
        var loadedShots: [Shot.ID: Shot] = [:]
        for id in library.shotIDs {
            if let shot = try storage.loadShot(id) {
                loadedShots[id] = shot
            }
        }

        self.storage = storage
        self.shots = loadedShots
        self.library = library

        // A Shot whose folder is gone leaves its Slot; a pending Shot with nothing on disk is stale.
        var cleaned = library
        cleaned.slots = library.slots.map { slot in
            var slot = slot
            slot.shots.removeAll { loadedShots[$0] == nil && storage.shotFolderExists($0) == false }
            return slot
        }
        if let pending = cleaned.pendingShot, loadedShots[pending] == nil {
            cleaned.pendingShot = nil
        }
        if cleaned != library {
            try commit(cleaned)
        }

        // A Shot captured before a crash is still pending; file it into the Current Slot.
        if cleaned.pendingShot != nil {
            try filePendingShot()
        }

        // Every Shot's `flattened.png` is brought up to date off the main actor.
        scheduleFlattenedRebuild()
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
        // Only Discard loses a Shot: an earlier pending Shot is filed at once.
        if let earlier = next.pendingShot, shots[earlier] != nil {
            next.slots[next.currentSlot - 1].shots.append(earlier)
        }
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
