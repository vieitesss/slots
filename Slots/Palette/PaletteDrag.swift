import CoreTransferable
import Foundation
import SlotsKit
import UniformTypeIdentifiers

/// One Shot on its way out of Slots: the PNG Copy gives it, with its Comment band and nothing
/// else, which is the file Copy names for it (spec 24, stories 106, 119, 121).
///
/// A card's drag names its Shot and the panel's container renders the file, so nothing is rendered
/// when the drag starts: a Shot dropped back inside the panel writes nothing (spec 24, Drag-out).
struct ShotDragFile: Transferable, Identifiable {
    /// The Shot being dragged.
    let id: Shot.ID
    /// The PNG Copy writes for this Shot, rendered when a drop asks for it.
    let file: @Sendable () async throws -> URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .png) { try SentTransferredFile(await $0.file()) }
    }
}

/// One file of a Slot on its way out of Slots: the PNG Copy Slot renders for that Shot, with its
/// Comment band and its `x/y` label (spec 24, stories 110 and 121).
///
/// A chip's drag carries one of these per Shot, which is how a whole Slot leaves Slots as a macOS
/// 26 multi-item drag. The file is rendered inside `file` when the drop reads it, never when the
/// drag starts, so a drag that lands back on Slots writes nothing (spec 24, Drag-out).
struct SlotDragFile: Transferable, Identifiable {
    /// The Shot's place in its Slot, from 1, which is the file Copy Slot names for it.
    let id: Int
    /// The Slot the file belongs to.
    let slot: Int
    /// The PNG Copy Slot writes for this Shot, rendered when a drop asks for it.
    let file: @Sendable () async throws -> URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .png) { try SentTransferredFile(await $0.file()) }
    }
}

/// A drag whose file the drop could not be given: the Shot or the Slot changed after the drag
/// began (spec 24, story 121).
enum PaletteDragError: Error {
    case noFile
}
