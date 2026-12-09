import CoreGraphics
import Foundation

/// The plain files under one root folder (ADR 0004).
///
/// ```
/// <root>/
///   library.json
///   Shots/<shot id>/
///     original.png
///     shot.json
/// ```
struct Storage: Sendable {
    static let originalName = "original.png"
    /// The cache of a Shot drawn in with its crop applied: regenerated when it is missing or stale.
    static let flattenedName = "flattened.png"

    let root: URL

    var libraryURL: URL { root.appending(path: "library.json") }
    var shotsDirectory: URL { root.appending(path: "Shots", directoryHint: .isDirectory) }

    func shotDirectory(_ id: Shot.ID) -> URL {
        shotsDirectory.appending(path: id.uuidString.lowercased(), directoryHint: .isDirectory)
    }

    func shotURL(_ id: Shot.ID) -> URL {
        shotDirectory(id).appending(path: "shot.json")
    }

    // MARK: - Library

    /// The library on disk, or `nil` on a first run.
    func loadLibrary() throws -> Library? {
        guard let data = try read(libraryURL) else { return nil }
        try checkVersion(of: data, file: "library.json")
        return try Documents.decoder.decode(Documents.LibraryDocument.self, from: data).library()
    }

    func libraryJSON(_ library: Library) throws -> Data {
        try Documents.encoder.encode(Documents.LibraryDocument(library))
    }

    func save(_ library: Library) throws {
        try write(libraryJSON(library), to: libraryURL)
    }

    // MARK: - Shots

    func loadShot(_ id: Shot.ID) throws -> Shot? {
        guard let data = try read(shotURL(id)) else { return nil }
        try checkVersion(of: data, file: "shot.json")
        return try Documents.decoder.decode(Documents.ShotDocument.self, from: data).shot()
    }

    /// Writes the Shot's folder completely: the image first, then `shot.json`.
    ///
    /// The caller writes `library.json` only after this returns, so the index
    /// never points at a half-written Shot.
    func createShot(_ shot: Shot, originalPNG: Data) throws {
        let folder = shotDirectory(shot.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try write(originalPNG, to: folder.appending(path: shot.original))
        try write(try shotJSON(shot), to: shotURL(shot.id))
    }

    func shotJSON(_ shot: Shot) throws -> Data {
        try Documents.encoder.encode(Documents.ShotDocument(shot))
    }

    func deleteShot(_ id: Shot.ID) throws {
        guard shotFolderExists(id) else { return }
        try FileManager.default.removeItem(at: shotDirectory(id))
    }

    /// A Shot whose folder is gone can never be shown again.
    func shotFolderExists(_ id: Shot.ID) -> Bool {
        FileManager.default.fileExists(atPath: shotDirectory(id).path)
    }

    // MARK: - Launch cleanup

    /// Deletes Shot folders the index does not reference, and image files inside a
    /// Shot folder that its `shot.json` does not reference (spec: crash safety).
    ///
    /// Only a launch does this: it is what makes a delete final after a quit, and
    /// what drops an abandoned original.
    func cleanUp(referenced: Set<Shot.ID>, shots: [Shot.ID: Shot]) throws {
        guard let folders = try? FileManager.default.contentsOfDirectory(atPath: shotsDirectory.path) else { return }
        for folder in folders {
            let url = shotsDirectory.appending(path: folder, directoryHint: .isDirectory)
            guard let id = UUID(uuidString: folder), referenced.contains(id) else {
                try FileManager.default.removeItem(at: url)
                continue
            }
            guard let shot = shots[id] else { continue }
            try cleanImages(in: url, keeping: shot.original)
        }
    }

    /// The `flattened.png` cache stays: it is not an abandoned image, and a missing one is regenerated anyway.
    ///
    /// A launch cleans a whole folder; the end of an editor session cleans one Shot's.
    func cleanImages(in folder: URL, keeping original: String) throws {
        let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path)
        let kept: Set<String> = [original, Self.flattenedName]
        for name in names ?? [] {
            let isImage = Self.imageExtensions.contains(URL(filePath: name).pathExtension.lowercased())
            guard kept.contains(name) == false, isImage else { continue }
            try FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }

    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "gif"]

    // MARK: - Files

    private func read(_ url: URL) throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    /// Never leaves a half-written file: the bytes land beside the target and are renamed into place.
    func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url, options: .atomic)
    }

    private func checkVersion(of data: Data, file: String) throws {
        let probe = try Documents.decoder.decode(Documents.VersionProbe.self, from: data)
        guard probe.version <= Documents.currentVersion else {
            throw StorageError.unsupportedVersion(file: file, found: probe.version)
        }
    }
}
