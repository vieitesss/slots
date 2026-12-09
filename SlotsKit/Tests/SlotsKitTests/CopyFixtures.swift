import Foundation
@testable import SlotsKit

/// Writes `library.json` as the app does: five Slots, named ones with a name, each listing its Shots.
func writeLibrary(
    in root: URL,
    slots: [(name: String?, shots: [Shot.ID])],
    currentSlot: Int = 1,
    pendingShot: Shot.ID? = nil
) throws {
    var json: [[String: Any]] = slots.map { slot in
        var entry: [String: Any] = ["shots": slot.shots.map(\.uuidString)]
        if let name = slot.name { entry["name"] = name }
        return entry
    }
    while json.count < Library.slotCount {
        json.append(["shots": [String]()])
    }
    var library: [String: Any] = ["version": 1, "currentSlot": currentSlot, "slots": json]
    if let pendingShot { library["pendingShot"] = pendingShot.uuidString }
    try JSONSerialization.data(withJSONObject: library).write(to: root.appending(path: "library.json"))
}
