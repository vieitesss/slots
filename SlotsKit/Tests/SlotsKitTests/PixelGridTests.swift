import CoreGraphics
@testable import SlotsKit
import Testing

struct PixelGridTests {
    @Test func aPointOnTheGridLandsOnTheCentreOfItsPixel() {
        #expect(PixelGrid.centre(of: 10.3, scale: 2) == 10.25)
        #expect(PixelGrid.centre(of: 10.7, scale: 1) == 10.5)
    }

    @Test func aPointOnACentreStaysAndABoundaryTakesThePixelItOpens() {
        #expect(PixelGrid.centre(of: 10.25, scale: 2) == 10.25)
        #expect(PixelGrid.centre(of: 10, scale: 1) == 10.5)
    }

    @Test func aPointOnTheScreenEdgeLandsOnTheCentreOfTheFirstPixel() {
        #expect(PixelGrid.centre(of: 0, scale: 1) == 0.5)
        #expect(PixelGrid.centre(of: 0, scale: 2) == 0.25)
    }
}
