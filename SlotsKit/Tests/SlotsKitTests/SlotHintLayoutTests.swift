import CoreGraphics
import XCTest

@testable import SlotsKit

final class SlotHintLayoutTests: XCTestCase {
    private let chip = CGRect(x: 900, y: 700, width: 20, height: 20)
    private let hint = CGSize(width: 60, height: 34)

    func testBelowHangsTheHintUnderTheChip() {
        let frame = SlotHintLayout.frame(forChip: chip, hintSize: hint, placement: .below)

        XCTAssertEqual(frame, CGRect(x: 900, y: 660, width: 60, height: 34))
    }

    func testAboveLiftsTheHintOverTheChip() {
        let frame = SlotHintLayout.frame(forChip: chip, hintSize: hint, placement: .above)

        XCTAssertEqual(frame, CGRect(x: 900, y: 726, width: 60, height: 34))
    }
}
