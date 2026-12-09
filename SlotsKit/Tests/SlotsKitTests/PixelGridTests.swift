import CoreGraphics
@testable import SlotsKit
import Testing

/// Where capture aims: the centre of a device pixel, so the one-device-pixel guides and the
/// three-device-pixel `+` land on whole pixels instead of blurring across the pair they straddle
/// (spec 24, story 10).
struct PixelGridTests {
    @Test func aPointOnTheGridLandsOnTheCentreOfItsPixel() {
        // At 2x, 10.3 pt sits inside device pixel 20, whose centre is 10.25 pt.
        #expect(PixelGrid.centre(of: 10.3, scale: 2) == 10.25)
        // At 1x, 10.7 pt sits inside device pixel 10, whose centre is 10.5 pt.
        #expect(PixelGrid.centre(of: 10.7, scale: 1) == 10.5)
    }

    @Test func aPointAlreadyOnACentreStaysWhereItIs() {
        #expect(PixelGrid.centre(of: 10.25, scale: 2) == 10.25)
        // A point exactly on the boundary belongs to the pixel it opens, not to a half pixel.
        #expect(PixelGrid.centre(of: 10, scale: 1) == 10.5)
    }

    @Test func aPointOnTheScreenEdgeLandsOnTheCentreOfTheFirstPixel() {
        // The screen's left and top edge is a boundary too, so it belongs to pixel 0 rather than
        // to a pixel outside the screen.
        #expect(PixelGrid.centre(of: 0, scale: 1) == 0.5)
        #expect(PixelGrid.centre(of: 0, scale: 2) == 0.25)
    }
}
