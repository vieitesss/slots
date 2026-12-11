import CoreGraphics
import Testing

@testable import SlotsKit

struct QRReaderTests {
    @Test func oneCodeDecodes() throws {
        let image = try #require(QRFixtures.canvas(
            CGSize(width: 400, height: 300),
            [("hello slots", CGPoint(x: 100, y: 60))]
        ))

        #expect(QRReader.payloads(in: image) == ["hello slots"])
    }

    @Test func twoCodesInARowComeBackLeftToRight() throws {
        // The left code sits lower than the right one, so a plain top-edge sort would swap them.
        let image = try #require(QRFixtures.canvas(
            CGSize(width: 800, height: 600),
            [("left", CGPoint(x: 60, y: 350)), ("right", CGPoint(x: 420, y: 380))]
        ))

        #expect(QRReader.payloads(in: image) == ["left", "right"])
    }

    @Test func codesComeBackTopToBottomBeforeLeftToRight() throws {
        let image = try #require(QRFixtures.canvas(
            CGSize(width: 800, height: 600),
            [
                ("below", CGPoint(x: 60, y: 40)),
                ("right", CGPoint(x: 420, y: 350)),
                ("left", CGPoint(x: 60, y: 380)),
            ]
        ))

        #expect(QRReader.payloads(in: image) == ["left", "right", "below"])
    }

    @Test func twoCodesWithTheSamePayloadComeBackOnce() throws {
        let image = try #require(QRFixtures.canvas(
            CGSize(width: 800, height: 600),
            [("twice", CGPoint(x: 60, y: 380)), ("twice", CGPoint(x: 420, y: 350))]
        ))

        #expect(QRReader.payloads(in: image) == ["twice"])
    }

    @Test func anImageWithNoCodeHasNoPayload() throws {
        let image = try #require(QRFixtures.canvas(CGSize(width: 400, height: 300), []))

        #expect(QRReader.payloads(in: image) == [])
    }

    @Test(arguments: [
        (payload: "https://example.com/a?b=1", isLink: true),
        (payload: "http://example.com", isLink: true),
        (payload: "HTTPS://example.com", isLink: true),
        (payload: "example.com", isLink: false),
        (payload: "hello slots", isLink: false),
        (payload: "file:///tmp/shot.png", isLink: false),
        (payload: "mailto:someone@example.com", isLink: false),
    ])
    func aLinkIsAURLWithAnHTTPFamilyScheme(payload: String, isLink: Bool) {
        #expect((QRReader.url(for: payload) != nil) == isLink)
        #expect(QRReader.url(for: payload)?.absoluteString == (isLink ? payload : nil))
    }
}
