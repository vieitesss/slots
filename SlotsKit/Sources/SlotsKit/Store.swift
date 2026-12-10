import AppKit
import CoreGraphics
import Foundation
import Observation

/// The only writer of the Slots files, and the in-memory library every view reads.
///
/// The editor and the palette edit these Shots directly, with no draft copies.
@MainActor
@Observable
public final class Store {
    public static var defaultRoot: URL {
        URL.applicationSupportDirectory.appending(
            path: "io.github.vieitesss.Slots",
            directoryHint: .isDirectory
        )
    }

    public static var defaultCaches: URL {
        URL.cachesDirectory.appending(
            path: "io.github.vieitesss.Slots",
            directoryHint: .isDirectory
        )
    }

    /// Where a Store's Copies go.
    ///
    /// A Store given a root writes nothing outside it, so a test's copies never land in the
    /// Caches folder the app uses.
    static func cachesRoot(beside root: URL?) -> URL {
        root?.appending(path: "Caches", directoryHint: .isDirectory) ?? defaultCaches
    }

    public private(set) var library: Library
    public private(set) var shots: [Shot.ID: Shot]

    @ObservationIgnored let storage: Storage
    @ObservationIgnored let copies: CopyFiles
    @ObservationIgnored let clipboard: ClipboardWriter
    @ObservationIgnored private let writer: FileWriter
    /// The refresh still running for a Shot, so a read waits for it instead of the render it replaced.
    @ObservationIgnored var refreshes: [Shot.ID: Task<Void, Never>] = [:]
    /// Shots deleted and not finalised yet: the folder stays while an undo is still possible.
    @ObservationIgnored private var deleted: [Shot.ID: Deleted] = [:]
    /// The hand-over of each Shot edit to the background writer, so `flush()` writes what an edit
    /// just scheduled instead of racing the hop.
    @ObservationIgnored private var writes: [Shot.ID: Task<Void, Never>] = [:]

    private struct Deleted {
        var shot: Shot
        var slot: Int
        var index: Int
    }

    /// - Parameters:
    ///   - root: the folder holding `library.json` and `Shots/`; the default Application Support one.
    ///   - caches: the folder Copy's temp files live in; beside a given root, or the default Caches one.
    ///   - pasteboard: where Copy lands.
    public init(
        root: URL? = nil,
        caches: URL? = nil,
        pasteboard: NSPasteboard = .general,
        debounce: Duration = .milliseconds(500)
    ) throws {
        let storage = Storage(root: root ?? Store.defaultRoot)
        var library: Library
        if let onDisk = try storage.loadLibrary() {
            library = onDisk
        } else {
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
        self.copies = CopyFiles(root: caches ?? Store.cachesRoot(beside: root))
        self.clipboard = ClipboardWriter(pasteboard: pasteboard)
        self.writer = FileWriter(storage: storage, delay: debounce)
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

        try storage.cleanUp(referenced: Set(library.shotIDs), shots: shots)

        try? copies.removeOldFolders(keeping: clipboard.copiedFolders())

        scheduleFlattenedRebuild()
    }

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
        // Only Discard loses a Shot: an earlier pending Shot is filed at once, at the top of the Slot.
        if let earlier = next.pendingShot, shots[earlier] != nil {
            next.slots[next.currentSlot - 1].shots.insert(earlier, at: 0)
        }
        next.pendingShot = shot.id
        try commit(next)
        shots[shot.id] = shot
        return shot.id
    }

    public func filePendingShot() throws {
        try filePendingShot(into: library.currentSlot)
    }

    /// Files the pending Shot into the given Slot, 1 through 5, at the top of its stack, and makes
    /// it current.
    public func filePendingShot(into slotNumber: Int) throws {
        guard let pending = library.pendingShot else { return }
        precondition(
            library.slots.indices.contains(slotNumber - 1),
            "Slot numbers run from 1 to \(Library.slotCount)"
        )

        var next = library
        next.slots[slotNumber - 1].shots.insert(pending, at: 0)
        next.currentSlot = slotNumber
        next.pendingShot = nil
        try commit(next)
    }

    public func discardPendingShot() throws {
        guard let pending = library.pendingShot else { return }
        try storage.deleteShot(pending)

        var next = library
        next.pendingShot = nil
        try commit(next)
        shots[pending] = nil
    }

    func writeOriginal(_ png: Data, for id: Shot.ID) throws -> String {
        let name = "original-\(UUID().uuidString.lowercased()).png"
        try storage.write(png, to: storage.shotDirectory(id).appending(path: name))
        return name
    }

    /// The Shot's `shot.json` reaches the disk through the background writer, and its cache is
    /// re-rendered at once, so a Copy that follows the edit never reads the image it replaced.
    public func updateShot(_ shot: Shot) {
        guard shots[shot.id] != nil else { return }
        shots[shot.id] = shot
        let id = shot.id
        writes[id] = Task { [weak self] in
            await self?.scheduleShotWrite(id)
        }
        reflatten(id)
    }

    func cleanUnreferencedImages(_ id: Shot.ID) throws {
        guard let shot = shots[id] else { return }
        try storage.cleanImages(in: storage.shotDirectory(id), keeping: shot.original)
    }

    private func scheduleShotWrite(_ id: Shot.ID) async {
        let storage = storage
        let data: @Sendable () async -> Data? = { [weak self] in
            await self?.shotJSONForWrite(id)
        }
        await writer.schedule(storage.shotURL(id), data: data)
    }

    /// The Shot's `shot.json` as it stands at write time. A Shot the Store no longer holds has
    /// nothing to write, so Discard, Delete and Clear Slot never bring its folder back.
    private func shotJSONForWrite(_ id: Shot.ID) -> Data? {
        guard let shot = shots[id] else { return nil }
        return try? storage.shotJSON(shot)
    }

    public func moveShot(_ id: Shot.ID, to slotNumber: Int) async {
        precondition(
            library.slots.indices.contains(slotNumber - 1),
            "Slot numbers run from 1 to \(Library.slotCount)"
        )
        guard let from = slotHolding(id) else { return }

        var next = library
        next.slots[from - 1].shots.removeAll { $0 == id }
        next.slots[slotNumber - 1].shots.insert(id, at: 0)
        await stage(next)
    }

    /// Moves a Shot `offset` places within its Slot: -1 is `⌘↑`, +1 is `⌘↓`.
    public func reorderShot(_ id: Shot.ID, by offset: Int) async {
        guard let slot = slotHolding(id),
              let index = library.slots[slot - 1].shots.firstIndex(of: id)
        else { return }
        await reorderShot(id, to: index + offset)
    }

    public func reorderShot(_ id: Shot.ID, to index: Int) async {
        guard let slot = slotHolding(id) else { return }
        var shots = library.slots[slot - 1].shots
        let from = shots.firstIndex(of: id) ?? 0
        let to = min(max(index, 0), shots.count - 1)
        guard from != to else { return }

        shots.remove(at: from)
        shots.insert(id, at: to)
        var next = library
        next.slots[slot - 1].shots = shots
        await stage(next)
    }

    public func viewSlot(_ slotNumber: Int) async {
        precondition(
            library.slots.indices.contains(slotNumber - 1),
            "Slot numbers run from 1 to \(Library.slotCount)"
        )
        guard library.currentSlot != slotNumber else { return }

        var next = library
        next.currentSlot = slotNumber
        await stage(next)
    }

    public func renameSlot(_ slotNumber: Int, to name: String?) async {
        precondition(
            library.slots.indices.contains(slotNumber - 1),
            "Slot numbers run from 1 to \(Library.slotCount)"
        )
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)

        var next = library
        next.slots[slotNumber - 1].name = trimmed?.isEmpty == false ? trimmed : nil
        guard next != library else { return }
        await stage(next)
    }

    public func deleteShot(_ id: Shot.ID) throws {
        guard let slot = slotHolding(id),
              let shot = shots[id],
              let index = library.slots[slot - 1].shots.firstIndex(of: id)
        else { return }

        var next = library
        next.slots[slot - 1].shots.remove(at: index)
        try commit(next)
        deleted[id] = Deleted(shot: shot, slot: slot, index: index)
        shots[id] = nil
    }

    public func undoDelete(_ id: Shot.ID) throws {
        guard let record = deleted[id] else { return }

        var next = library
        let index = min(record.index, next.slots[record.slot - 1].shots.count)
        next.slots[record.slot - 1].shots.insert(id, at: index)
        try commit(next)
        deleted[id] = nil
        shots[id] = record.shot
        // The Shot is back, so its `shot.json` has to reach the disk again: a write that ran
        // while it sat in the undo record found nothing to write.
        writes[id] = Task { [weak self] in
            await self?.scheduleShotWrite(id)
        }
    }

    public func finalizeDelete(_ id: Shot.ID) throws {
        guard deleted[id] != nil else { return }
        try storage.deleteShot(id)
        deleted[id] = nil
    }

    public func clearSlot(_ slotNumber: Int) throws {
        precondition(
            library.slots.indices.contains(slotNumber - 1),
            "Slot numbers run from 1 to \(Library.slotCount)"
        )
        let slot = library.slots[slotNumber - 1]
        guard slot.shots.isEmpty == false || slot.name != nil else { return }

        var next = library
        next.slots[slotNumber - 1] = Slot()
        try commit(next)
        for id in slot.shots {
            try storage.deleteShot(id)
            shots[id] = nil
        }
    }

    /// Writes everything waiting, including an edit made in this same event.
    public func flush() async throws {
        await settleWrites()
        try await writer.flush()
    }

    public func flushForQuit() async throws {
        await settleWrites()
        try await writer.flush()
        await flattenAllShots()
        for id in deleted.keys {
            try storage.deleteShot(id)
        }
        deleted.removeAll()
    }

    func slotHolding(_ id: Shot.ID) -> Int? {
        library.slots.firstIndex { $0.shots.contains(id) }.map { $0 + 1 }
    }

    private func libraryJSON() throws -> Data {
        try storage.libraryJSON(library)
    }

    private func stage(_ next: Library) async {
        library = next
        let url = storage.libraryURL
        let data: @Sendable () async -> Data? = { [weak self] in try? await self?.libraryJSON() }
        await writer.schedule(url, data: data)
    }

    /// Waits for every edit's write to reach the background writer, so the flush that follows has it.
    private func settleWrites() async {
        while writes.isEmpty == false {
            let pending = writes
            writes.removeAll()
            for write in pending.values { await write.value }
        }
    }

    private func commit(_ next: Library) throws {
        try storage.save(next)
        library = next
    }
}
