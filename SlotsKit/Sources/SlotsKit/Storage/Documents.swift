import CoreGraphics
import Foundation

/// The versioned shapes of the two JSON files on disk.
///
/// These mirror `Library` and `Shot` but carry the `version` field and are the
/// only place that knows how an older file maps forward.
enum Documents {
    /// The version this build writes. Bump it only with a migration in `library()` / `shot()`.
    static let currentVersion = 1

    struct LibraryDocument: Codable {
        var version: Int
        var slots: [Slot]
        var currentSlot: Int
        var pendingShot: Shot.ID?

        init(_ library: Library) {
            self.version = currentVersion
            self.slots = library.slots
            self.currentSlot = library.currentSlot
            self.pendingShot = library.pendingShot
        }

        func library() throws -> Library {
            // The five Slots are the model's invariant, whatever the file says.
            guard slots.count == Library.slotCount else {
                throw StorageError.wrongSlotCount(found: slots.count)
            }
            guard (1...Library.slotCount).contains(currentSlot) else {
                throw StorageError.currentSlotOutOfRange(found: currentSlot)
            }
            switch version {
            case 0:
                // v0 predates the Preview: it stored no pending Shot, so there is none to file.
                return Library(slots: slots, currentSlot: currentSlot, pendingShot: nil)
            case currentVersion:
                return Library(slots: slots, currentSlot: currentSlot, pendingShot: pendingShot)
            default:
                throw StorageError.unsupportedVersion(file: "library.json", found: version)
            }
        }
    }

    struct ShotDocument: Codable {
        var version: Int
        var id: Shot.ID
        var captured: Date
        var original: String
        var pixelSize: CGSize
        var scale: CGFloat
        var crop: CGRect?
        /// Optional only so a v0 file, which stored neither Markup nor Comment, still decodes.
        var markup: Markup?
        var comment: String?

        init(_ shot: Shot) {
            self.version = currentVersion
            self.id = shot.id
            self.captured = shot.captured
            self.original = shot.original
            self.pixelSize = shot.pixelSize
            self.scale = shot.scale
            self.crop = shot.crop
            self.markup = shot.markup
            self.comment = shot.comment
        }

        func shot() throws -> Shot {
            switch version {
            case 0, currentVersion:
                return Shot(
                    id: id,
                    captured: captured,
                    original: original,
                    pixelSize: pixelSize,
                    scale: scale,
                    crop: crop,
                    markup: markup ?? Markup(),
                    comment: comment ?? ""
                )
            default:
                throw StorageError.unsupportedVersion(file: "shot.json", found: version)
            }
        }
    }

    /// Reads just the `version` of a file, so a newer one is refused before its shape is parsed.
    struct VersionProbe: Decodable {
        var version: Int
    }

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
}
