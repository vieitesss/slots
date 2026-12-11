import CoreGraphics
import Foundation
@testable import SlotsKit
import Testing

struct QRPayloadTests {
    @Test(arguments: [
        (payload: "https://example.com/a?b=1", isLink: true),
        (payload: "http://example.com", isLink: true),
        (payload: "HTTPS://example.com", isLink: true),
        (payload: "example.com", isLink: false),
        (payload: "hello slots", isLink: false),
        (payload: "file:///tmp/shot.png", isLink: false),
        (payload: "javascript:alert(1)", isLink: false),
        (payload: "mailto:someone@example.com", isLink: false),
    ])
    func aLinkIsAURLWithAnHTTPFamilyScheme(payload: String, isLink: Bool) {
        switch QRPayload(payload) {
        case .link(let url):
            #expect(isLink)
            #expect(url.absoluteString == payload)
        case .text(let text):
            #expect(isLink == false)
            #expect(text == payload)
        }
    }
}

@Suite(.serialized)
@MainActor
struct StoreQRPayloadTests {
    @Test func aStoredShotWithACodeGivesItsPayload() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let size = CGSize(width: 400, height: 300)
        let canvas = try #require(QRFixtures.canvas(size, [("https://example.com/qr", CGPoint(x: 60, y: 20))]))
        let id = try writeShot(in: root, pixelSize: size, scale: 1, original: try QRFixtures.png(canvas))
        let store = try Store(root: root)

        let payloads = try await store.qrPayloads(for: id)

        let link = try #require(URL(string: "https://example.com/qr"))
        #expect(payloads == [.link(link)])
    }

    @Test func aStoredShotWithNoCodeHasNoPayload() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let size = CGSize(width: 400, height: 300)
        let id = try writeShot(in: root, pixelSize: size, scale: 1, original: try whitePNG(size))
        let store = try Store(root: root)

        #expect(try await store.qrPayloads(for: id).isEmpty)
    }
}
