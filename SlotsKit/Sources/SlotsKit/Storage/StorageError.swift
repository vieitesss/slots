import Foundation

/// A load that stopped. The file it names is left exactly as it was found.
public enum StorageError: Error, Equatable, LocalizedError {
    /// The file was written by a newer Slots than this one, so it is never read or overwritten.
    case unsupportedVersion(file: String, found: Int)

    public var errorDescription: String? {
        switch self {
        case let .unsupportedVersion(file, found):
            return "\(file) was written by a newer version of Slots (version \(found)); this version reads up to \(Documents.currentVersion)."
        }
    }
}
