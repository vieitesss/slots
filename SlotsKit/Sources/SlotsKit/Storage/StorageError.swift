import Foundation

/// A load that stopped. The file it names is left exactly as it was found.
public enum StorageError: Error, Equatable, LocalizedError {
    /// The file was written by a newer Slots than this one, so it is never read or overwritten.
    case unsupportedVersion(file: String, found: Int)
    /// `library.json` listed a number of Slots other than five.
    case wrongSlotCount(found: Int)
    /// `library.json` named a Current Slot outside 1 through 5.
    case currentSlotOutOfRange(found: Int)

    public var errorDescription: String? {
        switch self {
        case let .unsupportedVersion(file, found):
            return "\(file) was written by a newer version of Slots (version \(found)); this version reads up to \(Documents.currentVersion)."
        case let .wrongSlotCount(found):
            return "library.json lists \(found) Slots; Slots always has \(Library.slotCount)."
        case let .currentSlotOutOfRange(found):
            return "library.json names Slot \(found) as current; the Current Slot runs from 1 to \(Library.slotCount)."
        }
    }
}
