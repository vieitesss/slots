import CoreGraphics
import Foundation
@testable import SlotsKit
import Testing

@Suite(.serialized)
@MainActor
struct RenderTests {
    @Test func flattenedIsTheCropAtCapturedResolution() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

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
        #expect(image.width == 60)
        #expect(image.height == 20)
        #expect(isBlue(image.pixel(x: 0, y: 0)))
        #expect(isBlue(image.pixel(x: 30, y: 10)))
        #expect(isBlue(image.pixel(x: 59, y: 19)))
    }

    @Test func aCropPartlyOutsideTheImageRendersOnlyThePartInside() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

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
        await #expect(throws: RenderError.cannotRender(id)) {
            try await store.flattenedPNG(for: id)
        }
    }

    @Test func aCropBiggerThanTheImageClampsInsteadOfOverflowing() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

        let unrepresentableLength: CGFloat = 1e30
        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 100, height: 100),
            scale: 1,
            crop: CGRect(x: 0, y: 0, width: unrepresentableLength, height: 100),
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
        #expect(isRed(image.pixel(x: 8, y: 8)))
        #expect(isRed(image.pixel(x: 4, y: 4)))
        #expect(isRed(image.pixel(x: 11, y: 11)))
        #expect(isRed(image.pixel(x: 8, y: 20)) == false)
        #expect(isRed(image.pixel(x: 8, y: 1)) == false)
    }

    @Test func markupOutsideTheCropIsHidden() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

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

        #expect(thumbnail.width == 20)
        #expect(thumbnail.height == 15)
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
        let folder = shotFolder(root, id)
        let now = Date.now
        try twoTonePNG(CGSize(width: 12, height: 9), top: (0.2, 0.8, 0.35), bottom: (0.2, 0.8, 0.35))
            .write(to: folder.appending(path: "flattened.png"))
        try setModified(now.addingTimeInterval(-7200), of: folder.appending(path: "shot.json"))
        try setModified(now.addingTimeInterval(-7200), of: folder.appending(path: "original.png"))
        try setModified(now.addingTimeInterval(-3600), of: folder.appending(path: "flattened.png"))

        let store = try Store(root: root)
        store.reflatten(id)
        let image = try bitmap(try await store.flattenedPNG(for: id))

        #expect(image.width == 40)
        #expect(image.height == 30)
        #expect(isRed(image.pixel(x: 6, y: 6)))
    }

    @Test func aRequestMadeAfterARefreshIsServedByThatRefreshsRender() async throws {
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

        let store = try Store(root: root)
        try #require(await gate.next(within: .seconds(5)) == .rendered)

        try twoTonePNG(CGSize(width: 40, height: 30), top: (0, 0.48, 1), bottom: (0, 0.48, 1))
            .write(to: folder.appending(path: "original.png"), options: .atomic)
        store.reflatten(id)

        try #require(await gate.next(within: .seconds(5)) == .superseded)

        let copy = Task { try await store.flattenedPNG(for: id) }
        await gate.open()
        let image = try bitmap(try await copy.value)
        await FlattenedCache.shared.holdSeam()

        #expect(isBlue(image.pixel(x: 35, y: 25)))
        #expect(isRed(image.pixel(x: 6, y: 6)))
    }

    @Test func aCopyHeldUntilTheReleaseStillGetsTheNewRender() async throws {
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

        let store = try Store(root: root)
        try #require(await gate.next(within: .seconds(5)) == .rendered)

        try twoTonePNG(CGSize(width: 40, height: 30), top: (0, 0.48, 1), bottom: (0, 0.48, 1))
            .write(to: folder.appending(path: "original.png"), options: .atomic)

        let release = Task.detached {
            try? await Task.sleep(for: .milliseconds(100))
            await gate.open()
        }

        store.reflatten(id)
        let image = try bitmap(try await store.flattenedPNG(for: id))
        await release.value
        await FlattenedCache.shared.holdSeam()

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

        _ = try Store(root: otherRoot)
        let reached = await gate.next(within: .milliseconds(500))
        #expect(reached == nil, "another Store's render reached the held seam")

        await gate.open()
        await FlattenedCache.shared.holdSeam()
    }

    @Test func aLoupeMagnifiesWhatIsUnderItsCentre() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }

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
        #expect(isGreen(image.pixel(x: 21, y: 15)))
        #expect(isBlue(image.pixel(x: 24, y: 15)))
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
        for (mark, spot) in [
            ("line", CGPoint(x: 12, y: 2)),
            ("arrow", CGPoint(x: 12, y: 20)),
            ("ellipse", CGPoint(x: 24, y: 6)),
            ("pen", CGPoint(x: 10, y: 26)),
            ("highlighter", CGPoint(x: 28, y: 30)),
            ("text", CGPoint(x: 42, y: 26)),
            ("loupe", CGPoint(x: 50, y: 6)),
        ] {
            #expect(image.hasInk(near: spot), "the \(mark) mark drew nothing at \(spot)")
        }
    }
}
