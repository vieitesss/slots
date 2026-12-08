import Foundation

/// One of the five Slots: an optional name and an ordered list of Shots.
///
/// `name` is `nil` until the Slot is renamed; the Slot then shows as "Slot N",
/// where N is its position in `Library.slots` plus one.
public struct Slot: Codable, Equatable, Sendable {
    public var name: String?
    public var shots: [Shot.ID]

    public init(name: String? = nil, shots: [Shot.ID] = []) {
        self.name = name
        self.shots = shots
    }
}
