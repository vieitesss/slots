import CoreGraphics
import Foundation
@testable import SlotsKit
import Testing

/// The renderer and its cache, driven through the Store the way the palette does (spec 527-555).
@Suite(.serialized)
@MainActor
struct RenderTests {
    @Test func flattenedIsTheCropAtCapturedResolution() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        // 80x60 pixels at scale 2 is 40x30 points, its top half green and its bottom half blue.
        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 80, height: 60),
            scale: 2,
            crop: CGRect(x: 5, y: 16, width: 30, height: 10),
            original: try twoTonePNG(CGSize(width: 80, height: 60), top: (0.2, 0.8, 0.35), bottom: (0, 0.48, 1))
        )

        let store = try Store(root: root)
        await store.flattenAllShots()

        let png = try #require(flattenedPNG(in: root, id))
        let image = try bitmap(png)
        // 30x10 points of the capture, at its own 2x: the bottom half, so no mark can explain it.
        #expect(image.width == 60)
        #expect(image.height == 20)
        #expect(isBlue(image.pixel(x: 0, y: 0)))
        #expect(isBlue(image.pixel(x: 30, y: 10)))
        #expect(isBlue(image.pixel(x: 59, y: 19)))
    }

    @Test func aCropPartlyOutsideTheImageRendersOnlyThePartInside() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        // 100x100 points at scale 1, its top half green and its bottom half blue. The crop asks
        // for 100x100 points from (50, 50) but only a 50x50 quarter of the capture is there.
        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 100, height: 100),
            scale: 1,
            crop: CGRect(x: 50, y: 50, width: 100, height: 100),
            original: try twoTonePNG(CGSize(width: 100, height: 100), top: (0.2, 0.8, 0.35), bottom: (0, 0.48, 1))
        )

        let store = try Store(root: root)
        await store.flattenAllShots()

        let image = try bitmap(try #require(flattenedPNG(in: root, id)))
        try #require(image.width == 50)
        try #require(image.height == 50)
        // Every corner is the bottom quarter of the capture, never a transparent pad.
        for (x, y) in [(0, 0), (49, 0), (0, 49), (49, 49)] {
            #expect(isBlue(image.pixel(x: x, y: y)), "the pixel at \(x),\(y) is not the capture")
        }
    }

    @Test func aCropWhollyOutsideTheImageCannotRender() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 100, height: 100),
            scale: 1,
            crop: CGRect(x: 200, y: 200, width: 50, height: 50),
            original: try whitePNG(CGSize(width: 100, height: 100))
        )

        let store = try Store(root: root)
        // Nothing of the capture is inside the crop, so there is no image to draw.
        await #expect(throws: RenderError.cannotRender(id)) {
            try await store.flattenedPNG(for: id)
        }
    }

    @Test func aCropBiggerThanTheImageClampsInsteadOfOverflowing() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        // A shot.json can carry any number: 1e30 points of crop must clamp to the capture.
        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 100, height: 100),
            scale: 1,
            crop: CGRect(x: 0, y: 0, width: 1e30, height: 100),
            original: try whitePNG(CGSize(width: 100, height: 100))
        )

        let store = try Store(root: root)
        await store.flattenAllShots()

        let image = try bitmap(try #require(flattenedPNG(in: root, id)))
        #expect(image.width == 100)
        #expect(image.height == 100)
    }

    @Test func aFilledRedRectShowsRedPixelsAtItsPosition() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        // 40x30 points cropped from (10, 5): the mark sits inside it at (12, 7), 4x4 points.
        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 80, height: 60),
            scale: 2,
            crop: CGRect(x: 10, y: 5, width: 20, height: 15),
            marks: [rectMark(CGRect(x: 12, y: 7, width: 4, height: 4))],
            original: try whitePNG(CGSize(width: 80, height: 60))
        )

        let store = try Store(root: root)
        await store.flattenAllShots()

        let image = try bitmap(try #require(flattenedPNG(in: root, id)))
        #expect(image.width == 40)
        #expect(image.height == 30)
        // The mark starts 2 points into the crop, at 2 pixels per point.
        #expect(isRed(image.pixel(x: 8, y: 8)))
        #expect(isRed(image.pixel(x: 4, y: 4)))
        #expect(isRed(image.pixel(x: 11, y: 11)))
        // Nothing above or below it: a mark drawn upside down would land here instead.
        #expect(isRed(image.pixel(x: 8, y: 20)) == false)
        #expect(isRed(image.pixel(x: 8, y: 1)) == false)
    }

    @Test func markupOutsideTheCropIsHidden() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        // A mark well outside the crop, and one inside it so the test knows drawing happened.
        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 80, height: 60),
            scale: 2,
            crop: CGRect(x: 10, y: 5, width: 20, height: 15),
            marks: [
                rectMark(CGRect(x: 0, y: 0, width: 4, height: 4)),
                rectMark(CGRect(x: 20, y: 5, width: 3, height: 3), ink: "green"),
            ],
            original: try whitePNG(CGSize(width: 80, height: 60))
        )

        let store = try Store(root: root)
        await store.flattenAllShots()

        let image = try bitmap(try #require(flattenedPNG(in: root, id)))
        #expect(image.redCount == 0)
        // The mark inside the crop is drawn, so the empty red is the crop hiding the other one.
        #expect(isGreen(image.pixel(x: 24, y: 4)))
    }

    @Test func aMissingFlattenedIsRegeneratedOnLoad() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 40, height: 30),
            scale: 1,
            marks: [rectMark(CGRect(x: 4, y: 4, width: 6, height: 6))],
            original: try whitePNG(CGSize(width: 40, height: 30))
        )
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, id).appending(path: "flattened.png").path) == false)

        let store = try Store(root: root)
        await store.flattenAllShots()

        let image = try bitmap(try #require(flattenedPNG(in: root, id)))
        #expect(image.width == 40)
        #expect(image.height == 30)
        #expect(isRed(image.pixel(x: 6, y: 6)))
    }

    @Test func aQuitWaitsForEveryShotsFlattenedImage() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 40, height: 30),
            scale: 1,
            marks: [rectMark(CGRect(x: 4, y: 4, width: 6, height: 6))],
            original: try whitePNG(CGSize(width: 40, height: 30))
        )
        #expect(FileManager.default.fileExists(atPath: shotFolder(root, id).appending(path: "flattened.png").path) == false)

        let store = try Store(root: root)
        try await store.flushForQuit()

        // The quit entry point leaves every Shot's cache on disk, not a render still in flight.
        let image = try bitmap(try #require(flattenedPNG(in: root, id)))
        #expect(isRed(image.pixel(x: 6, y: 6)))
    }

    @Test func outOfDateFlattenedIsRegenerated() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 40, height: 30),
            scale: 1,
            marks: [rectMark(CGRect(x: 4, y: 4, width: 6, height: 6))],
            original: try whitePNG(CGSize(width: 40, height: 30))
        )
        // A cache older than the Shot that produced it: green where the Shot draws red.
        let folder = shotFolder(root, id)
        let now = Date.now
        try twoTonePNG(CGSize(width: 40, height: 30), top: (0.2, 0.8, 0.35), bottom: (0.2, 0.8, 0.35))
            .write(to: folder.appending(path: "flattened.png"))
        try setModified(now.addingTimeInterval(-7200), of: folder.appending(path: "original.png"))
        try setModified(now.addingTimeInterval(-3600), of: folder.appending(path: "flattened.png"))
        try setModified(now, of: folder.appending(path: "shot.json"))

        let store = try Store(root: root)
        await store.flattenAllShots()

        let image = try bitmap(try #require(flattenedPNG(in: root, id)))
        #expect(isRed(image.pixel(x: 6, y: 6)))
    }

    @Test func anUpToDateFlattenedIsLeftAlone() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 40, height: 30),
            scale: 1,
            marks: [rectMark(CGRect(x: 4, y: 4, width: 6, height: 6))],
            original: try whitePNG(CGSize(width: 40, height: 30))
        )
        // A cache newer than the Shot, so it is the current one even though it disagrees.
        let folder = shotFolder(root, id)
        let now = Date.now
        try twoTonePNG(CGSize(width: 12, height: 9), top: (0.2, 0.8, 0.35), bottom: (0.2, 0.8, 0.35))
            .write(to: folder.appending(path: "flattened.png"))
        try setModified(now.addingTimeInterval(-7200), of: folder.appending(path: "shot.json"))
        try setModified(now.addingTimeInterval(-7200), of: folder.appending(path: "original.png"))
        try setModified(now.addingTimeInterval(-3600), of: folder.appending(path: "flattened.png"))

        let store = try Store(root: root)
        await store.flattenAllShots()

        let image = try bitmap(try #require(flattenedPNG(in: root, id)))
        #expect(image.width == 12)
        #expect(image.height == 9)
    }

    @Test func aThumbnailIsTheFlattenedImageDownsampled() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 80, height: 60),
            scale: 2,
            original: try whitePNG(CGSize(width: 80, height: 60))
        )

        let store = try Store(root: root)
        let thumbnail = try await store.thumbnail(for: id, maxPixelSize: 20)

        // 80x60 pixels keeps its 4:3 shape inside 20 pixels.
        #expect(thumbnail.width == 20)
        #expect(thumbnail.height == 15)
        // No thumbnail file: the palette downsamples the cache every time.
        let folder = try FileManager.default.contentsOfDirectory(atPath: shotFolder(root, id).path)
        #expect(folder.sorted() == ["flattened.png", "original.png", "shot.json"])
    }

    @Test func aCopyWaitsForTheReRenderInsteadOfAStaleCache() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 40, height: 30),
            scale: 1,
            marks: [rectMark(CGRect(x: 4, y: 4, width: 6, height: 6))],
            original: try whitePNG(CGSize(width: 40, height: 30))
        )
        // A cache that looks current but predates the Markup: a plain read would return it.
        let folder = shotFolder(root, id)
        let now = Date.now
        try twoTonePNG(CGSize(width: 12, height: 9), top: (0.2, 0.8, 0.35), bottom: (0.2, 0.8, 0.35))
            .write(to: folder.appending(path: "flattened.png"))
        try setModified(now.addingTimeInterval(-7200), of: folder.appending(path: "shot.json"))
        try setModified(now.addingTimeInterval(-7200), of: folder.appending(path: "original.png"))
        try setModified(now.addingTimeInterval(-3600), of: folder.appending(path: "flattened.png"))

        let store = try Store(root: root)
        store.reflatten(id)
        // The Copy that arrives while the render is still pending gets the render, never the file.
        let image = try bitmap(try await store.flattenedPNG(for: id))

        #expect(image.width == 40)
        #expect(image.height == 30)
        #expect(isRed(image.pixel(x: 6, y: 6)))
    }

    @Test func aRequestMadeAfterARefreshWaitsForTheNewRender() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 40, height: 30),
            scale: 1,
            marks: [rectMark(CGRect(x: 4, y: 4, width: 6, height: 6))],
            original: try whitePNG(CGSize(width: 40, height: 30))
        )
        let folder = shotFolder(root, id)
        let gate = SeamGate()
        await FlattenedCache.shared.holdSeam(for: folder.appending(path: FlattenedCache.fileName)) {
            point, _ in await gate.reach(point)
        }

        // Loading schedules a render, held here once it has the bytes of the white capture.
        let store = try Store(root: root)
        try #require(await gate.next(within: .seconds(5)) == .rendered)

        // The capture changes on disk after the render in flight has read it.
        try twoTonePNG(CGSize(width: 40, height: 30), top: (0, 0.48, 1), bottom: (0, 0.48, 1))
            .write(to: folder.appending(path: "original.png"), options: .atomic)
        store.reflatten(id)

        // A refresh registers its render before it waits, so what follows is served by that one.
        try #require(await gate.next(within: .seconds(5)) == .superseded)

        let copy = Task { try await store.flattenedPNG(for: id) }
        await gate.open()
        let image = try bitmap(try await copy.value)
        await FlattenedCache.shared.holdSeam()

        // The capture as it is now, not the one the held render read.
        #expect(isBlue(image.pixel(x: 35, y: 25)))
        #expect(isRed(image.pixel(x: 6, y: 6)))
    }

    @Test func aCopyMadeBeforeTheRefreshReachesTheCacheStillGetsTheNewRender() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 40, height: 30),
            scale: 1,
            marks: [rectMark(CGRect(x: 4, y: 4, width: 6, height: 6))],
            original: try whitePNG(CGSize(width: 40, height: 30))
        )
        let folder = shotFolder(root, id)
        let gate = SeamGate()
        await FlattenedCache.shared.holdSeam(for: folder.appending(path: FlattenedCache.fileName)) {
            point, _ in await gate.reach(point)
        }

        // Loading schedules a render; it holds the white capture and waits before it writes.
        let store = try Store(root: root)
        try #require(await gate.next(within: .seconds(5)) == .rendered)

        // The capture changes on disk after the render in flight has read it.
        try twoTonePNG(CGSize(width: 40, height: 30), top: (0, 0.48, 1), bottom: (0, 0.48, 1))
            .write(to: folder.appending(path: "original.png"), options: .atomic)

        // The held render is let go while the Copy waits, so the Copy, not the test, is what
        // holds this up: nothing between the refresh and the Copy may be awaited.
        let release = Task.detached {
            try? await Task.sleep(for: .milliseconds(100))
            await gate.open()
        }

        store.reflatten(id)
        let image = try bitmap(try await store.flattenedPNG(for: id))
        await release.value
        await FlattenedCache.shared.holdSeam()

        // The capture as it is now, not the one the render the refresh replaced had read.
        #expect(isBlue(image.pixel(x: 35, y: 25)))
        #expect(isRed(image.pixel(x: 6, y: 6)))
    }

    @Test func aHeldSeamHoldsNothingButTheCacheFileItWasGiven() async throws {
        let heldRoot = try makeRoot()
        defer { removeRoot(heldRoot) }
        let otherRoot = try makeRoot()
        defer { removeRoot(otherRoot) }

        let held = try writeShot(
            in: heldRoot,
            pixelSize: CGSize(width: 40, height: 30),
            scale: 1,
            original: try whitePNG(CGSize(width: 40, height: 30))
        )
        try writeShot(
            in: otherRoot,
            pixelSize: CGSize(width: 40, height: 30),
            scale: 1,
            original: try whitePNG(CGSize(width: 40, height: 30))
        )

        let file = shotFolder(heldRoot, held).appending(path: FlattenedCache.fileName)
        let gate = SeamGate()
        await FlattenedCache.shared.holdSeam(for: file) { point, _ in await gate.reach(point) }

        // Another Store's render is no business of this hold: not held, and not reported here.
        _ = try Store(root: otherRoot)
        let reached = await gate.next(within: .milliseconds(500))
        #expect(reached == nil, "another Store's render reached the held seam")

        // Nothing stays held, whatever the expectation said.
        await gate.open()
        await FlattenedCache.shared.holdSeam()
    }

    @Test func aLoupeMagnifiesWhatIsUnderItsCentre() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        // Green left of x=20, blue right of it. The lens sits at (17, 15) and zooms 2x.
        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 40, height: 30),
            scale: 1,
            marks: [loupeMark(center: CGPoint(x: 17, y: 15), radius: 10, zoom: 2)],
            original: try splitPNG(CGSize(width: 40, height: 30), left: (0.2, 0.8, 0.35), right: (0, 0.48, 1))
        )

        let store = try Store(root: root)
        await store.flattenAllShots()

        let image = try bitmap(try #require(flattenedPNG(in: root, id)))
        // The boundary is 3 points right of the centre, so through a 2x lens it lands at 6.
        #expect(isGreen(image.pixel(x: 21, y: 15)))
        #expect(isBlue(image.pixel(x: 24, y: 15)))
        // Outside the lens the capture is untouched.
        #expect(isGreen(image.pixel(x: 15, y: 15)))
        #expect(isBlue(image.pixel(x: 34, y: 15)))
    }

    @Test func everyKindOfMarkIsDrawn() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 60, height: 40),
            scale: 1,
            marks: [
                lineMark(from: CGPoint(x: 4, y: 2), to: CGPoint(x: 20, y: 2)),
                arrowMark(from: CGPoint(x: 4, y: 20), to: CGPoint(x: 20, y: 20)),
                ellipseMark(CGRect(x: 24, y: 2, width: 12, height: 8)),
                penMark([CGPoint(x: 4, y: 30), CGPoint(x: 10, y: 26), CGPoint(x: 16, y: 30)]),
                highlighterMark([CGPoint(x: 22, y: 30), CGPoint(x: 34, y: 30)]),
                textMark("Hi", in: CGRect(x: 38, y: 24, width: 18, height: 10), fontSize: 6, filled: true),
                loupeMark(center: CGPoint(x: 50, y: 12), radius: 6),
            ],
            original: try whitePNG(CGSize(width: 60, height: 40))
        )

        let store = try Store(root: root)
        await store.flattenAllShots()

        let image = try bitmap(try #require(flattenedPNG(in: root, id)))
        #expect(image.width == 60)
        #expect(image.height == 40)
        for spot in [
            CGPoint(x: 12, y: 2),   // line
            CGPoint(x: 12, y: 20),  // arrow
            CGPoint(x: 24, y: 6),   // ellipse
            CGPoint(x: 10, y: 26),  // pen
            CGPoint(x: 28, y: 30),  // highlighter
            CGPoint(x: 42, y: 26),  // text label
            CGPoint(x: 50, y: 6),   // loupe ring
        ] {
            #expect(image.hasInk(near: spot), "nothing drawn at \(spot)")
        }
    }
}
