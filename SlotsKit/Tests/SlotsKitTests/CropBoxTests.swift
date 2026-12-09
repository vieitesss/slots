import XCTest

@testable import SlotsKit

/// The crop box's rules, checked on their own: the same rules the editor's Crop mode runs on.
final class CropBoxTests: XCTestCase {
    /// A 1000 × 600 image in image points, which is the box's room.
    private let image = CGRect(x: 0, y: 0, width: 1000, height: 600)

    // MARK: - Hit regions

    func testCornerGrabIsASquareAroundTheCorner() {
        let box = CGRect(x: 100, y: 100, width: 400, height: 300)

        XCTAssertEqual(CropBox.target(at: CGPoint(x: 100, y: 100), of: box, in: image), .grip(.topLeft))
        XCTAssertEqual(
            CropBox.target(at: CGPoint(x: 100 + 13, y: 100 + 13), of: box, in: image),
            .grip(.topLeft)
        )
        XCTAssertEqual(
            CropBox.target(at: CGPoint(x: 500 - 13, y: 100 + 13), of: box, in: image),
            .grip(.topRight)
        )
        XCTAssertEqual(
            CropBox.target(at: CGPoint(x: 500 - 13, y: 400 - 13), of: box, in: image),
            .grip(.bottomRight)
        )
        XCTAssertEqual(
            CropBox.target(at: CGPoint(x: 100 + 13, y: 400 - 13), of: box, in: image),
            .grip(.bottomLeft)
        )
    }

    func testEachWholeEdgeResizesItsSide() {
        let box = CGRect(x: 100, y: 100, width: 400, height: 300)

        // Anywhere along a side, away from the corners.
        XCTAssertEqual(CropBox.target(at: CGPoint(x: 300, y: 100), of: box, in: image), .grip(.top))
        XCTAssertEqual(CropBox.target(at: CGPoint(x: 300, y: 400), of: box, in: image), .grip(.bottom))
        XCTAssertEqual(CropBox.target(at: CGPoint(x: 100, y: 250), of: box, in: image), .grip(.left))
        XCTAssertEqual(CropBox.target(at: CGPoint(x: 500, y: 250), of: box, in: image), .grip(.right))
    }

    func testInsideMovesAndOutsideDrawsANewBox() {
        let box = CGRect(x: 100, y: 100, width: 400, height: 300)

        XCTAssertEqual(CropBox.target(at: CGPoint(x: 300, y: 250), of: box, in: image), .move)
        XCTAssertEqual(CropBox.target(at: CGPoint(x: 800, y: 50), of: box, in: image), .newBox)
    }

    func testAPressOffTheImageTakesHoldOfNothing() {
        let box = CGRect(x: 100, y: 100, width: 400, height: 300)

        XCTAssertNil(CropBox.target(at: CGPoint(x: -5, y: 250), of: box, in: image))
        XCTAssertNil(CropBox.target(at: CGPoint(x: 500, y: 900), of: box, in: image))
    }

    func testAGripOnTheImagesOwnEdgeIsGrabbedOnTheEdge() {
        // An uncropped Shot starts with the box around the whole image, so its right and bottom
        // sides are the image's own: a press exactly there still takes the grip.
        let capture = CGRect(x: 0, y: 0, width: 400, height: 300)

        XCTAssertEqual(
            CropBox.target(at: CGPoint(x: 400, y: 300), of: capture, in: capture),
            .grip(.bottomRight)
        )
        XCTAssertEqual(
            CropBox.target(at: CGPoint(x: 400, y: 150), of: capture, in: capture),
            .grip(.right)
        )
        XCTAssertEqual(
            CropBox.target(at: CGPoint(x: 200, y: 300), of: capture, in: capture),
            .grip(.bottom)
        )
    }

    func testAGripIsGrabbedFromTheRoomAroundTheImage() {
        // The sheet keeps `cropHandleRoom` around the image so the handles at its edge have
        // somewhere to be grabbed: a press in that room takes the grip it is near.
        let capture = CGRect(x: 0, y: 0, width: 400, height: 300)

        XCTAssertEqual(
            CropBox.target(at: CGPoint(x: -5, y: -5), of: capture, in: capture),
            .grip(.topLeft)
        )
        XCTAssertEqual(
            CropBox.target(at: CGPoint(x: -5, y: 150), of: capture, in: capture),
            .grip(.left)
        )
    }

    func testTheNearestCornerTakesAPressOnASmallBox() {
        // A box smaller than its grab areas has corners whose squares cover each other, which is
        // what a small box on a grown Shot looks like: the corner under the press takes it.
        let capture = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        let box = CGRect(x: 100, y: 100, width: 20, height: 20)
        func target(_ point: CGPoint) -> CropBox.Target? {
            CropBox.target(at: point, of: box, in: capture, cornerGrab: 28, edgeGrab: 14)
        }

        XCTAssertEqual(target(CGPoint(x: 120, y: 120)), .grip(.bottomRight))
        XCTAssertEqual(target(CGPoint(x: 100, y: 120)), .grip(.bottomLeft))
        XCTAssertEqual(target(CGPoint(x: 120, y: 100)), .grip(.topRight))
        XCTAssertEqual(target(CGPoint(x: 100, y: 100)), .grip(.topLeft))
    }

    // MARK: - Resizing

    func testACornerResizeLeavesTheOppositeCornerStill() {
        let box = CGRect(x: 100, y: 100, width: 400, height: 300)

        XCTAssertEqual(
            CropBox.resized(box, grip: .bottomRight, to: CGPoint(x: 600, y: 500), in: image),
            CGRect(x: 100, y: 100, width: 500, height: 400)
        )
        XCTAssertEqual(
            CropBox.resized(box, grip: .topLeft, to: CGPoint(x: 50, y: 20), in: image),
            CGRect(x: 50, y: 20, width: 450, height: 380)
        )
    }

    func testAnEdgeResizeMovesOnlyItsSide() {
        let box = CGRect(x: 100, y: 100, width: 400, height: 300)

        XCTAssertEqual(
            CropBox.resized(box, grip: .right, to: CGPoint(x: 700, y: 10), in: image),
            CGRect(x: 100, y: 100, width: 600, height: 300)
        )
        XCTAssertEqual(
            CropBox.resized(box, grip: .top, to: CGPoint(x: 20, y: 40), in: image),
            CGRect(x: 100, y: 40, width: 400, height: 360)
        )
    }

    func testAResizeStopsAtTheSmallestBox() {
        let box = CGRect(x: 100, y: 100, width: 400, height: 300)
        let smallest = CropBox.minimumSize

        // Dragged past the far side, the box keeps its smallest size and the still side stays.
        let squashed = CropBox.resized(box, grip: .right, to: CGPoint(x: 0, y: 0), in: image)
        XCTAssertEqual(squashed.minX, box.minX)
        XCTAssertEqual(squashed.width, smallest)
        XCTAssertEqual(squashed.height, box.height)

        let flattened = CropBox.resized(box, grip: .top, to: CGPoint(x: 0, y: 600), in: image)
        XCTAssertEqual(flattened.minY, box.maxY - smallest)
        XCTAssertEqual(flattened.height, smallest)
        XCTAssertEqual(flattened.width, box.width)
    }

    func testAResizeNeverLeavesTheImage() {
        let box = CGRect(x: 100, y: 100, width: 400, height: 300)

        XCTAssertEqual(
            CropBox.resized(box, grip: .bottomRight, to: CGPoint(x: 4000, y: 4000), in: image),
            CGRect(x: 100, y: 100, width: 900, height: 500)
        )
        XCTAssertEqual(
            CropBox.resized(box, grip: .left, to: CGPoint(x: -200, y: 0), in: image),
            CGRect(x: 0, y: 100, width: 500, height: 300)
        )
    }

    // MARK: - Moving

    func testMoveMovesTheWholeBox() {
        let box = CGRect(x: 100, y: 100, width: 400, height: 300)

        XCTAssertEqual(
            CropBox.moved(box, by: CGVector(dx: 30, dy: -40), in: image),
            CGRect(x: 130, y: 60, width: 400, height: 300)
        )
    }

    func testMoveIsClampedToTheImage() {
        let box = CGRect(x: 100, y: 100, width: 400, height: 300)

        XCTAssertEqual(
            CropBox.moved(box, by: CGVector(dx: -400, dy: -400), in: image),
            CGRect(x: 0, y: 0, width: 400, height: 300)
        )
        XCTAssertEqual(
            CropBox.moved(box, by: CGVector(dx: 900, dy: 900), in: image),
            CGRect(x: 600, y: 300, width: 400, height: 300)
        )
    }

    // MARK: - Drawing a new box

    func testADragDrawsABoxInEitherDirection() {
        XCTAssertEqual(
            CropBox.drawn(from: CGPoint(x: 700, y: 500), to: CGPoint(x: 200, y: 100), in: image),
            CGRect(x: 200, y: 100, width: 500, height: 400)
        )
        XCTAssertEqual(
            CropBox.drawn(from: CGPoint(x: 200, y: 100), to: CGPoint(x: 700, y: 500), in: image),
            CGRect(x: 200, y: 100, width: 500, height: 400)
        )
    }

    func testAClickDrawsNoBox() {
        XCTAssertNil(
            CropBox.drawn(from: CGPoint(x: 300, y: 300), to: CGPoint(x: 300, y: 300), in: image)
        )
        // A press that has moved less than the drag it takes to draw one is a click too.
        XCTAssertNil(
            CropBox.drawn(from: CGPoint(x: 300, y: 300), to: CGPoint(x: 302, y: 301), in: image)
        )
    }

    func testADragStopsAtTheImage() {
        XCTAssertEqual(
            CropBox.drawn(from: CGPoint(x: 900, y: 500), to: CGPoint(x: 5000, y: 5000), in: image),
            CGRect(x: 900, y: 500, width: 100, height: 100)
        )
    }

    func testAShortDragStillDrawsTheSmallestBox() {
        let drawn = CropBox.drawn(from: CGPoint(x: 300, y: 300), to: CGPoint(x: 304, y: 303), in: image)
        let smallest = CropBox.minimumSize

        XCTAssertEqual(drawn?.width, smallest)
        XCTAssertEqual(drawn?.height, smallest)
        XCTAssertEqual(drawn?.minX, 300)
        XCTAssertEqual(drawn?.minY, 300)
    }

    func testAShortDragAtTheEdgeKeepsTheSmallestBoxOnTheImage() {
        let drawn = CropBox.drawn(from: CGPoint(x: 1000, y: 600), to: CGPoint(x: 990, y: 590), in: image)
        let smallest = CropBox.minimumSize

        XCTAssertEqual(drawn?.width, smallest)
        XCTAssertEqual(drawn?.height, smallest)
        XCTAssertEqual(drawn?.minX, 1000 - smallest)
        XCTAssertEqual(drawn?.maxY, 600)
    }

    // MARK: - What it saves

    func testTheWholeImageSavesNoCrop() {
        XCTAssertNil(CropBox.crop(for: image, in: image))
        XCTAssertNil(CropBox.crop(for: CGRect(x: 0, y: 0, width: 1000, height: 2000), in: image))
        XCTAssertEqual(
            CropBox.crop(for: CGRect(x: 100, y: 100, width: 400, height: 300), in: image),
            CGRect(x: 100, y: 100, width: 400, height: 300)
        )
    }
}
