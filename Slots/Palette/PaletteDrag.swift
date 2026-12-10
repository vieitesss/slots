import CoreTransferable
import Foundation
import SlotsKit
import UniformTypeIdentifiers

struct ShotDragFile: Transferable, Identifiable {
    let id: Shot.ID
    let file: @Sendable () async throws -> URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .png) { try SentTransferredFile(await $0.file()) }
    }
}

struct SlotDragFile: Transferable, Identifiable {
    let id: Int
    let slot: Int
    let file: @Sendable () async throws -> URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .png) { try SentTransferredFile(await $0.file()) }
    }
}

enum PaletteDragError: Error {
    case noFile
}
