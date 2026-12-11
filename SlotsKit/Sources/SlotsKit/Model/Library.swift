import Foundation

/// The whole index: always five Slots, the Current Slot, and the pending Shot.
///
/// A Slot's number is its position plus one and is never stored.
public struct Library: Codable, Equatable, Sendable {
    public static let slotCount = 5

    /// The five Slots, in number order.
    public var slots: [Slot]
    /// The number, 1 through 5, of the Current Slot.
    public var currentSlot: Int
    public var pendingShot: Shot.ID?

    public init(slots: [Slot], currentSlot: Int, pendingShot: Shot.ID? = nil) {
        self.slots = slots
        self.currentSlot = currentSlot
        self.pendingShot = pendingShot
    }

    public static var firstRun: Library {
        Library(slots: Array(repeating: Slot(), count: slotCount), currentSlot: 1)
    }

    /// Every Shot the index references, pending Shot included.
    public var shotIDs: [Shot.ID] {
        slots.flatMap(\.shots) + (pendingShot.map { [$0] } ?? [])
    }

    /// The name a Slot shows: its own, or "Slot N" until it is renamed.
    public func label(forSlot number: Int) -> String {
        guard slots.indices.contains(number - 1) else { return "Slot \(number)" }
        return slots[number - 1].name ?? "Slot \(number)"
    }
}
