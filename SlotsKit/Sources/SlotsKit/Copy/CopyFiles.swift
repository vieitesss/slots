import Foundation

/// The temp PNGs a Copy writes, under `<caches>/Copies/<copy id>/` (spec 371-406).
struct CopyFiles: Sendable {
    /// A folder nobody pasted for this long goes, on launch and on every copy.
    static let lifetime: TimeInterval = 24 * 60 * 60

    let root: URL

    init(root: URL) {
        self.root = root
    }

    var directory: URL {
        root.appending(path: "Copies", directoryHint: .isDirectory)
    }

    /// A folder of its own for one copy's files.
    func makeFolder() throws -> URL {
        let folder = directory.appending(path: UUID().uuidString.lowercased(), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Writes one copy's PNGs into a folder of their own, sweeping old folders first.
    ///
    /// Plain file work, so the Store runs it off the main actor: a large Slot's copy never
    /// blocks the editor (spec story 122).
    func write(_ files: [(name: String, png: Data)], keeping kept: Set<URL>) throws -> [URL] {
        try removeOldFolders(keeping: kept)
        let folder = try makeFolder()
        return try files.map { file in
            let url = folder.appending(path: file.name)
            try file.png.write(to: url, options: .atomic)
            return url
        }
    }

    /// Deletes every copy folder older than `lifetime`, except the ones the clipboard holds.
    func removeOldFolders(keeping kept: Set<URL>) throws {
        let manager = FileManager.default
        let folders = (try? manager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        let now = Date.now
        for folder in folders where kept.contains(folder.standardizedFileURL) == false {
            let modified = (try? folder.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate) ?? .distantPast
            guard now.timeIntervalSince(modified) > Self.lifetime else { continue }
            do {
                try manager.removeItem(at: folder)
            } catch let error as NSError where Self.isAlreadyGone(error) {
                // Two copies too close together sweep the same folder: the one that loses the race
                // finds it gone, which is what the sweep wanted.
            }
        }
    }

    /// Whether a failed removal means the folder is already gone, so the sweep is done with it.
    private static func isAlreadyGone(_ error: NSError) -> Bool {
        switch (error.domain, error.code) {
        case (NSCocoaErrorDomain, CocoaError.Code.fileNoSuchFile.rawValue): true
        case (NSPOSIXErrorDomain, Int(POSIXErrorCode.ENOENT.rawValue)): true
        default: false
        }
    }

    /// A file's name: the Slot's name, or "slot-N", plus the Shot's position, e.g. `login-bug-2.png`.
    static func fileName(slotName: String?, slotNumber: Int, position: Int) -> String {
        "\(hyphenated(slotName) ?? "slot-\(slotNumber)")-\(position).png"
    }

    /// A name as a file name: lowercase, no spaces, one hyphen between words.
    private static func hyphenated(_ name: String?) -> String? {
        guard let name else { return nil }
        var cleaned = ""
        var lastWasHyphen = false
        for character in name.lowercased() {
            if character.isLetter || character.isNumber {
                cleaned.append(character)
                lastWasHyphen = false
            } else if !cleaned.isEmpty && !lastWasHyphen {
                cleaned.append("-")
                lastWasHyphen = true
            }
        }
        while cleaned.hasSuffix("-") { cleaned.removeLast() }
        return cleaned.isEmpty ? nil : cleaned
    }
}
