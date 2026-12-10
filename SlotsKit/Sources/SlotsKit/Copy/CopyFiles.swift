import Foundation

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

    func makeFolder() throws -> URL {
        let folder = directory.appending(path: UUID().uuidString.lowercased(), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Writes one copy's PNGs into a folder of their own, sweeping old folders first.
    ///
    /// Plain file work the Store runs off the main actor, so a large Slot's copy never blocks the
    /// editor.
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

    private static func isAlreadyGone(_ error: NSError) -> Bool {
        switch (error.domain, error.code) {
        case (NSCocoaErrorDomain, CocoaError.Code.fileNoSuchFile.rawValue): true
        case (NSPOSIXErrorDomain, Int(POSIXErrorCode.ENOENT.rawValue)): true
        default: false
        }
    }

    static func fileName(slotName: String?, slotNumber: Int, position: Int) -> String {
        "\(hyphenated(slotName) ?? "slot-\(slotNumber)")-\(position).png"
    }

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
