import XCTest

@testable import SlotsKit

/// What one click on the Menu bar icon opens (spec 24, Menu bar icon): a left click opens the
/// palette, a right click or a `⌃`-click opens the menu.
final class MenuBarClickTests: XCTestCase {
    func testALeftClickOpensThePalette() {
        XCTAssertEqual(MenuBarClick(button: .left, controlHeld: false), .palette)
    }

    func testAControlLeftClickOpensTheMenu() {
        XCTAssertEqual(MenuBarClick(button: .left, controlHeld: true), .menu)
    }

    /// AppKit rewrites a `⌃`-click as a right-mouse click and its flags arrive with no `⌃` in
    /// them, so the button that was clicked has to be what decides.
    func testARightClickOpensTheMenuWithoutControlInItsFlags() {
        XCTAssertEqual(MenuBarClick(button: .right, controlHeld: false), .menu)
    }

    func testARightClickOpensTheMenuWithControlHeld() {
        XCTAssertEqual(MenuBarClick(button: .right, controlHeld: true), .menu)
    }
}
