import CoreGraphics
import XCTest

@testable import SlotsKit

final class SlotChipTests: XCTestCase {
    func testASlotShowsItsNameOnceRenamed() {
        var library = Library.firstRun
        XCTAssertEqual(library.label(forSlot: 2), "Slot 2")

        library.slots[1].name = "Login bug"

        XCTAssertEqual(library.label(forSlot: 2), "Login bug")
        XCTAssertEqual(library.label(forSlot: 1), "Slot 1")
    }

    func testAHoveredChipShowsItsWholeNameWhenItsRowHasRoom() {
        let width = SlotChipLayout.hoveredWidth(
            nameWidth: 60,
            numberWidth: 20,
            rowWidth: 300,
            rowFixedWidth: 210
        )

        XCTAssertEqual(width, 60)
    }

    func testAHoveredChipStopsWhereItsRowEnds() {
        let width = SlotChipLayout.hoveredWidth(
            nameWidth: 400,
            numberWidth: 20,
            rowWidth: 300,
            rowFixedWidth: 210
        )

        XCTAssertEqual(width, 110)
    }

    func testAHoveredChipNeverWidensItsRowNorShrinksBelowItsNumber() {
        for rowWidth in stride(from: 120.0, through: 600.0, by: 20.0) {
            let width = SlotChipLayout.hoveredWidth(
                nameWidth: 500,
                numberWidth: 20,
                rowWidth: rowWidth,
                rowFixedWidth: 210
            )

            XCTAssertGreaterThanOrEqual(width, 20, "row \(rowWidth)")
            XCTAssertLessThanOrEqual(width + (210 - 20), max(rowWidth, 210), "row \(rowWidth)")
        }
    }
}
