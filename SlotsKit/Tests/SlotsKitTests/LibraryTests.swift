import XCTest

@testable import SlotsKit

final class LibraryTests: XCTestCase {
    func testASlotShowsItsNameOnceRenamed() {
        var library = Library.firstRun
        XCTAssertEqual(library.label(forSlot: 2), "Slot 2")

        library.slots[1].name = "Login bug"

        XCTAssertEqual(library.label(forSlot: 2), "Login bug")
        XCTAssertEqual(library.label(forSlot: 1), "Slot 1")
    }
}
