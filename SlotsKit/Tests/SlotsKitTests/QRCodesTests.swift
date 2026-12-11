@testable import SlotsKit
import Testing

struct QRCodesTests {
    @Test func oneCodeNamesItsOwnAction() {
        #expect([QRPayload("hello slots")].actionTitle == "Copy QR")
        #expect([QRPayload("https://example.com")].actionTitle == "Open Link")
        #expect([QRPayload("hello slots")].showsMenu == false)
    }

    @Test func severalCodesShareOneMenu() {
        let codes = [QRPayload("hello slots"), QRPayload("https://example.com")]

        #expect(codes.actionTitle == "QR")
        #expect(codes.showsMenu)
    }

    @Test func noCodeHasNoAction() {
        #expect([QRPayload]().actionTitle == nil)
        #expect([QRPayload]().showsMenu == false)
    }
}
