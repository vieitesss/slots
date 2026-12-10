import CoreGraphics
import Foundation

enum Documents {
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
            guard slots.count == Library.slotCount else {
                throw StorageError.wrongSlotCount(found: slots.count)
            }
            guard (1...Library.slotCount).contains(currentSlot) else {
                throw StorageError.currentSlotOutOfRange(found: currentSlot)
            }
            switch version {
            case 0:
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
