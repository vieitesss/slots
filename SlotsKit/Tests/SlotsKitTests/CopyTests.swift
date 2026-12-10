import AppKit
import CoreGraphics
import Foundation
@testable import SlotsKit
import Testing

/// Copy, its Comment band, and the temp files it writes (spec 371-406).
@Suite(.serialized)
@MainActor
struct CopyTests {
    @Test func copyDrawsTheCommentBandBelowTheImage() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let original = try twoTonePNG(
            CGSize(width: 900, height: 400),
            top: (0.2, 0.8, 0.35),
            bottom: (0, 0.48, 1)
        )
        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 900, height: 400),
            scale: 1,
            comment: "Login fails on retry",
            original: original
        )

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        await store.flattenAllShots()
        try await store.copy(id)

        let copied = try copiedBitmap(pasteboard)
        // Bitmap row 0 is the top of the PNG: the image keeps the top rows, the band takes the rest.
        let imageHeight = 400
        #expect(copied.width == 900)
        #expect(copied.height > imageHeight, "no band below the image")
        #expect(hasInk(copied, rows: 0..<imageHeight) == false, "the image was drawn on")
        #expect(hasInk(copied, rows: imageHeight..<copied.height), "the Comment is not drawn in the band")
    }

    @Test func copyWithoutACommentGivesJustTheImage() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        // A Comment of only whitespace is no Comment either.
        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 900, height: 400),
            scale: 1,
            comment: "  \n\t ",
            original: try whitePNG(CGSize(width: 900, height: 400))
        )

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        await store.flattenAllShots()
        try await store.copy(id)

        let flattened = try bitmap(try #require(flattenedPNG(in: root, id)))
        let copied = try copiedBitmap(pasteboard)
        #expect(copied.width == flattened.width)
        #expect(copied.height == flattened.height)
        #expect(hasInk(copied, rows: 0..<copied.height) == false, "an empty band was added")
    }

    @Test func copyImageLeavesTheBandOff() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 900, height: 400),
            scale: 1,
            comment: "Login fails on retry",
            original: try whitePNG(CGSize(width: 900, height: 400))
        )

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        await store.flattenAllShots()
        try await store.copyImage(id)

        let flattened = try bitmap(try #require(flattenedPNG(in: root, id)))
        let copied = try copiedBitmap(pasteboard)
        #expect(copied.width == flattened.width)
        #expect(copied.height == flattened.height)
    }

    @Test func copyGivesOnePasteboardItemWithTheFileURLAndThePNG() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 900, height: 400),
            scale: 1,
            comment: "Login fails on retry",
            original: try whitePNG(CGSize(width: 900, height: 400))
        )

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        try await store.copy(id)

        let items = try #require(pasteboard.pasteboardItems)
        #expect(items.count == 1)
        let item = try #require(items.first)
        let string = try #require(item.string(forType: .fileURL))
        let url = try #require(URL(string: string))
        // The file is a temp PNG of ours, and the same PNG rides on the item.
        #expect(url.pathExtension == "png")
        #expect(url.path.hasPrefix(caches.standardizedFileURL.path))
        #expect(FileManager.default.fileExists(atPath: url.path))
        let data = try #require(item.data(forType: .png))
        #expect(try bitmap(data).width == 900)
        // No text: a paste target that takes both would show the Comment twice.
        #expect(item.string(forType: .string) == nil)
        #expect(pasteboard.types?.contains(.string) == false)
    }

    @Test func copyCommentGivesTheExactPlainTextAndNothingElse() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let comment = "Login fails on retry\n  and only on retry"
        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 100, height: 80),
            scale: 1,
            comment: comment,
            original: try whitePNG(CGSize(width: 100, height: 80))
        )

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        #expect(store.canCopyComment(id))
        try await store.copyComment(id)

        #expect(pasteboard.string(forType: .string) == comment)
        // Text only: no file and no image ride along.
        let items = try #require(pasteboard.pasteboardItems)
        #expect(items.count == 1)
        #expect(items[0].string(forType: .fileURL) == nil)
        #expect(items[0].data(forType: .png) == nil)
    }

    @Test func copyCommentWithNoCommentCopiesNothing() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 100, height: 80),
            scale: 1,
            comment: "   \n ",
            original: try whitePNG(CGSize(width: 100, height: 80))
        )

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        #expect(store.canCopyComment(id) == false)
        pasteboard.clearContents()
        pasteboard.setString("keep me", forType: .string)

        try await store.copyComment(id)

        // A no-op leaves what was already on the pasteboard alone.
        #expect(pasteboard.string(forType: .string) == "keep me")
    }

    @Test func aNarrowShotIsCentredOnAn800PixelBand() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 400, height: 300),
            scale: 1,
            comment: "Short",
            original: try twoTonePNG(
                CGSize(width: 400, height: 300),
                top: (0.2, 0.8, 0.35),
                bottom: (0, 0.48, 1)
            )
        )

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        await store.flattenAllShots()
        try await store.copy(id)

        let copied = try copiedBitmap(pasteboard)
        #expect(copied.width == 800)
        // The image keeps the top rows and sits in the middle, so both of its sides are the band's background.
        let imageBottom = 299
        #expect(isBlue(copied.pixel(x: 400, y: imageBottom)))
        #expect(isBlue(copied.pixel(x: 200, y: imageBottom)))
        #expect(isBandPaper(copied.pixel(x: 0, y: imageBottom)))
        #expect(isBandPaper(copied.pixel(x: 199, y: imageBottom)))
        #expect(isBandPaper(copied.pixel(x: 600, y: imageBottom)))
        #expect(isBandPaper(copied.pixel(x: 799, y: imageBottom)))
        // Below the image the band's own background runs the whole way across.
        let lastRow = copied.height - 1
        for x in [0, 199, 200, 400, 600, 799] {
            #expect(isBandPaper(copied.pixel(x: x, y: lastRow)))
        }
    }

    @Test func copySlotGivesOneFilePerShotInSlotOrderWithLabels() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let first = try copyShot(in: root, comment: "first")
        let second = try copyShot(in: root, comment: "")
        try writeLibrary(in: root, slots: [(name: "Login bug", shots: [first, second])])

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        #expect(store.canCopySlot(1))
        try await store.copySlot(1)

        let items = try #require(pasteboard.pasteboardItems)
        #expect(items.count == 2)
        let names = try items.map { item -> String in
            let string = try #require(item.string(forType: .fileURL))
            return try #require(URL(string: string)).lastPathComponent
        }
        #expect(names == ["login-bug-1.png", "login-bug-2.png"])
        // A Shot without a Comment still gets its own band: the label alone says where it sits.
        for item in items {
            let data = try #require(item.data(forType: .png))
            let copied = try bitmap(data)
            #expect(copied.width == 800)
            // Row 0 is the top: the image takes the first 300 rows, the band the rest.
            let imageHeight = 300
            #expect(copied.height > imageHeight, "no band under \(copied.width)x\(copied.height)")
            #expect(hasInk(copied, rows: imageHeight..<copied.height), "no label in the band")
        }
    }

    @Test func copySlotOfOneShotCopiesExactlyLikeCopy() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let id = try copyShot(in: root, comment: "only one")
        try writeLibrary(in: root, slots: [(nil, [id]), (nil, []), (nil, [id])])

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        try await store.copy(id)
        let copyData = try #require(try copiedBitmapData(pasteboard))
        let single = try bitmap(copyData)
        try await store.copySlot(3)
        let fromSlot = try copiedBitmap(pasteboard)

        // No label for a Slot of one: the same band as a plain Copy, drawn the same way.
        #expect(fromSlot.width == single.width)
        #expect(fromSlot.height == single.height)
    }

    @Test func copyOfMarkedShotsGivesThemInSlotOrderWithTheirOwnLabels() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let first = try copyShot(in: root, comment: "first")
        let middle = try copyShot(in: root, comment: "left out")
        let last = try copyShot(in: root, comment: "")
        try writeLibrary(in: root, slots: [(name: "Login bug", shots: [first, middle, last])])

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        // Marked out of order: a copy still comes in the Slot's order, not the marks'.
        try await store.copyShots([last, first], ofSlot: 1)

        let items = try #require(pasteboard.pasteboardItems)
        #expect(items.count == 2)
        let names = try items.map { item -> String in
            let string = try #require(item.string(forType: .fileURL))
            return try #require(URL(string: string)).lastPathComponent
        }
        // The name keeps the Shot's place in the Slot, not its place among the marks.
        #expect(names == ["login-bug-1.png", "login-bug-3.png"])
        // A marked Shot without a Comment still gets its band: the label counts the marks.
        for item in items {
            let data = try #require(item.data(forType: .png))
            let copied = try bitmap(data)
            #expect(copied.width == 800, "a labelled band is as wide as Copy Slot's")
            let imageHeight = 300
            #expect(copied.height > imageHeight, "no band under \(copied.width)x\(copied.height)")
            #expect(hasInk(copied, rows: imageHeight..<copied.height), "no label in the band")
        }
    }

    /// The bands count the marks: a marked Copy of two Shots out of three draws the bands a Slot of
    /// those two would, so `1/2`… `2/2` and never `1/3`… `3/3`.
    @Test func copyOfMarkedShotsLabelsTheBandsOverTheMarks() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let first = try copyShot(in: root, comment: "first")
        let middle = try copyShot(in: root, comment: "left out")
        let last = try copyShot(in: root, comment: "last")
        try writeLibrary(in: root, slots: [(name: "Login bug", shots: [first, middle, last])])

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        try await store.copyShots([first, last], ofSlot: 1)
        let marked = try #require(pasteboard.pasteboardItems)

        // The same two Shots in a Slot of their own, copied the way Copy Slot copies.
        let wholeRoot = try makeRoot()
        defer { removeRoot(wholeRoot) }
        let wholeCaches = try makeRoot()
        defer { removeRoot(wholeCaches) }
        let wholePasteboard = Self.privatePasteboard()
        let onlyFirst = try copyShot(in: wholeRoot, comment: "first")
        let onlyLast = try copyShot(in: wholeRoot, comment: "last")
        try writeLibrary(in: wholeRoot, slots: [(name: "Login bug", shots: [onlyFirst, onlyLast])])
        let whole = try Store(root: wholeRoot, caches: wholeCaches, pasteboard: wholePasteboard)
        try await whole.copySlot(1)
        let reference = try #require(wholePasteboard.pasteboardItems)

        #expect(marked.count == reference.count)
        for (fromMarks, fromSlot) in zip(marked, reference) {
            let markedPNG = try bitmap(try #require(fromMarks.data(forType: .png)))
            let slotPNG = try bitmap(try #require(fromSlot.data(forType: .png)))
            #expect(markedPNG.width == slotPNG.width)
            #expect(markedPNG.height == slotPNG.height)
            #expect(markedPNG.bytes == slotPNG.bytes, "the band is not the one Copy Slot draws")
        }
    }

    @Test func copyOfOneMarkedShotCopiesExactlyLikeCopy() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let first = try copyShot(in: root, comment: "only one")
        let second = try copyShot(in: root, comment: "not this one")
        try writeLibrary(in: root, slots: [(nil, [first, second])])

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        try await store.copy(first)
        let copy = try copiedBitmap(pasteboard)
        try await store.copyShots([first], ofSlot: 1)
        let marked = try copiedBitmap(pasteboard)

        // No label for one mark: the same band a plain Copy draws.
        #expect(marked.width == copy.width)
        #expect(marked.height == copy.height)
    }

    @Test func copySlotOfASlotWithNoShotsCopiesNothing() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        #expect(store.canCopySlot(2) == false)
        #expect(store.canCopySlotComments(2) == false)
        pasteboard.clearContents()
        pasteboard.setString("keep me", forType: .string)

        try await store.copySlot(2)
        try await store.copySlotComments(2)

        #expect(pasteboard.string(forType: .string) == "keep me")
        let files = try await store.copyFiles(forSlot: 2)
        #expect(files.isEmpty)
    }

    @Test func copySlotCommentsPutsEveryCommentUnderItsPositionAndSkipsTheRest() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let first = try copyShot(in: root, comment: "first thing")
        let silent = try copyShot(in: root, comment: "  ")
        let last = try copyShot(in: root, comment: "last thing")
        try writeLibrary(in: root, slots: [(nil, [first, silent, last])])

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        #expect(store.canCopySlotComments(1))
        try await store.copySlotComments(1)

        #expect(pasteboard.string(forType: .string) == "1/3\nfirst thing\n\n3/3\nlast thing")
        #expect(pasteboard.pasteboardItems?.first?.data(forType: .png) == nil)
    }

    @Test func copySlotCommentsWithNoCommentsAtAllCopiesNothing() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let first = try copyShot(in: root, comment: "")
        let second = try copyShot(in: root, comment: " \n")
        try writeLibrary(in: root, slots: [(nil, [first, second])])

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        #expect(store.canCopySlotComments(1) == false)
        pasteboard.clearContents()
        pasteboard.setString("keep me", forType: .string)

        try await store.copySlotComments(1)

        #expect(pasteboard.string(forType: .string) == "keep me")
    }

    @Test func theFilesCopyWouldWriteComeFromCopyFilesWithThePasteboardUntouched() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let id = try copyShot(in: root, comment: "drag me")
        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        try await store.copy(id)
        let onPasteboard = try #require(try copiedBitmapData(pasteboard))
        let firstURL = try #require(pasteboard.pasteboardItems?.first?.string(forType: .fileURL))

        let files = try await store.copyFiles(for: id)

        #expect(files.count == 1)
        #expect(try Data(contentsOf: files[0]) == onPasteboard)
        // Drag-out gets the same files, and nothing about the pasteboard changes.
        #expect(pasteboard.pasteboardItems?.first?.string(forType: .fileURL) == firstURL)
    }

    @Test func oldCopyFoldersGoOnLaunchAndOnEveryCopyButNeverTheClipboards() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()
        let copies = caches.appending(path: "Copies", directoryHint: .isDirectory)

        let id = try copyShot(in: root, comment: "a day old")
        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        try await store.copy(id)
        let clipboardFolder = try #require(clipboardCopyFolder(pasteboard))
        try setModified(.now.addingTimeInterval(-25 * 60 * 60), of: clipboardFolder)

        // A folder from an older session, a day old and on nobody's clipboard.
        let stale = copies.appending(path: UUID().uuidString.lowercased(), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: stale, withIntermediateDirectories: true)
        try setModified(.now.addingTimeInterval(-25 * 60 * 60), of: stale)

        let relaunched = try Store(root: root, caches: caches, pasteboard: pasteboard)
        #expect(FileManager.default.fileExists(atPath: stale.path) == false)
        #expect(FileManager.default.fileExists(atPath: clipboardFolder.path))

        // Every copy sweeps too, and still keeps the folder the pasteboard points at.
        let newer = copies.appending(path: UUID().uuidString.lowercased(), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: newer, withIntermediateDirectories: true)
        try setModified(.now.addingTimeInterval(-25 * 60 * 60), of: newer)
        try await relaunched.copy(id)
        #expect(FileManager.default.fileExists(atPath: newer.path) == false)

        // That copy replaced the clipboard, so the next one lets the old folder go.
        try await relaunched.copy(id)
        #expect(FileManager.default.fileExists(atPath: clipboardFolder.path) == false)
    }

    @Test func copiesAtOnceAllSucceedWhileTheOldFoldersGo() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let copies = caches.appending(path: "Copies", directoryHint: .isDirectory)

        // No Comment: a band would draw the Comment, and the first band of a run is a CoreText
        // font lookup that is not what this test is about.
        let id = try writeShot(
            in: root,
            pixelSize: CGSize(width: 400, height: 300),
            scale: 1,
            comment: "",
            original: try twoTonePNG(CGSize(width: 400, height: 300), top: (0.2, 0.8, 0.35), bottom: (0, 0.48, 1))
        )
        let store = try Store(root: root, caches: caches, pasteboard: Self.privatePasteboard())

        // Two quick ⌘C presses, or a Copy and a drag-out, sweep the same day-old folders at the same
        // time: whichever sweep loses the race finds the folder already gone, which is not a failure.
        var failures: [String] = []
        for round in 1...5 {
            var stale: [URL] = []
            for index in 0..<12 {
                let folder = copies.appending(path: "old-\(round)-\(index)", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try setModified(.now.addingTimeInterval(-25 * 60 * 60), of: folder)
                stale.append(folder)
            }

            let copiesAtOnce = (0..<8).map { _ in
                Task { @MainActor () -> String? in
                    do {
                        try await store.copy(id)
                        return nil
                    } catch {
                        return "\(error)"
                    }
                }
            }
            for copy in copiesAtOnce {
                if let failure = await copy.value { failures.append(failure) }
            }
            let survived = stale.filter { FileManager.default.fileExists(atPath: $0.path) }
            #expect(survived.isEmpty, "day-old copy folders survived round \(round): \(survived)")
        }

        #expect(failures.count == 0, "\(failures.count) of 40 concurrent copies failed, first: \(failures.first ?? "")")
    }

    @Test func aLongCommentWrapsInsteadOfBeingTruncated() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        // One line far wider than the band, and a Comment that fits in one, on the same Shot.
        let long = try writeShot(
            in: root,
            pixelSize: CGSize(width: 900, height: 400),
            scale: 1,
            comment: String(repeating: "wrapping ", count: 80),
            original: try whitePNG(CGSize(width: 900, height: 400))
        )
        let short = try writeShot(
            in: root,
            pixelSize: CGSize(width: 900, height: 400),
            scale: 1,
            comment: "hi",
            original: try whitePNG(CGSize(width: 900, height: 400))
        )
        try writeLibrary(in: root, slots: [(nil, [long, short])])

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        try await store.copy(long)
        let wrapped = try copiedBitmap(pasteboard).height - 400
        try await store.copy(short)
        let oneLine = try copiedBitmap(pasteboard).height - 400

        #expect(oneLine > 0)
        #expect(wrapped > oneLine * 2, "a long Comment did not wrap")
    }

    @Test func copyFilesLiveUnderTheCachesRootInAFolderOfTheirOwn() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let pasteboard = Self.privatePasteboard()

        let id = try copyShot(in: root, comment: "where am I")
        // No caches root given: the Store's root is the only one it writes under.
        let store = try Store(root: root, pasteboard: pasteboard)
        try await store.copy(id)

        let string = try #require(pasteboard.pasteboardItems?.first?.string(forType: .fileURL))
        let url = try #require(URL(string: string))
        let copies = root.standardizedFileURL.appending(path: "Caches/Copies", directoryHint: .isDirectory)
        #expect(url.deletingLastPathComponent().deletingLastPathComponent() == copies)
        #expect(url.lastPathComponent == "slot-1-1.png")
    }

    @Test func copySlotNamesAnUnnamedSlotAfterItsNumber() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }

        let first = try copyShot(in: root, comment: "a")
        let second = try copyShot(in: root, comment: "b")
        try writeLibrary(in: root, slots: [(nil, []), (nil, [first, second])])

        let store = try Store(root: root, caches: caches, pasteboard: Self.privatePasteboard())
        let files = try await store.copyFiles(forSlot: 2)
        #expect(files.map(\.lastPathComponent) == ["slot-2-1.png", "slot-2-2.png"])
    }
    @Test func copySlotDoesNotWaitForARenderOfAShotInAnotherSlot() async throws {
        let root = try makeRoot()
        defer { removeRoot(root) }
        let caches = try makeRoot()
        defer { removeRoot(caches) }
        let pasteboard = Self.privatePasteboard()

        let first = try copyShot(in: root, comment: "first")
        let second = try copyShot(in: root, comment: "second")
        let elsewhere = try copyShot(in: root, comment: "in another Slot")
        try writeLibrary(in: root, slots: [("Login bug", [first, second]), (nil, [elsewhere])])

        // The other Slot's Shot has a render in flight that finishes only when this test lets it.
        let held = shotFolder(root, elsewhere).appending(path: FlattenedCache.fileName)
        let gate = SeamGate()
        await FlattenedCache.shared.holdSeam(for: held) { point, _ in await gate.reach(point) }
        let release = GateRelease()

        let store = try Store(root: root, caches: caches, pasteboard: pasteboard)
        try #require(await gate.next(within: .seconds(5)) == .rendered)

        // Let go well after the copy should be done: a Copy Slot that waits for that render fails
        // on the flag instead of leaving the suite waiting for it.
        let guardian = Task.detached {
            try? await Task.sleep(for: .seconds(1))
            await release.open()
            await gate.open()
        }

        try await store.copySlot(1)
        let waited = await release.isOpen
        await guardian.value
        await gate.open()
        await FlattenedCache.shared.holdSeam()

        #expect(waited == false, "Copy Slot waited for a render of a Shot in another Slot")
        let items = try #require(pasteboard.pasteboardItems)
        #expect(items.count == 2)
        let names = try items.map { item -> String in
            let string = try #require(item.string(forType: .fileURL))
            return try #require(URL(string: string)).lastPathComponent
        }
        #expect(names == ["login-bug-1.png", "login-bug-2.png"])
        for item in items {
            let png = try #require(item.data(forType: .png))
            #expect(try bitmap(png).width == 800)
        }
    }
}

// MARK: - Helpers

extension CopyTests {
    /// Whether the held render has been let go, so a copy that waited for it can be told from one
    /// that did not.
    private actor GateRelease {
        private(set) var isOpen = false

        func open() { isOpen = true }
    }

    /// A pasteboard of its own for each test, so no run reads another's items.
    static func privatePasteboard() -> NSPasteboard {
        NSPasteboard(name: .init(UUID().uuidString))
    }

    /// The image on the pasteboard's first item, read back from its `public.file-url`.
    func copiedBitmapData(_ pasteboard: NSPasteboard) throws -> Data? {        guard let item = pasteboard.pasteboardItems?.first,
              let string = item.string(forType: .fileURL),
              let url = URL(string: string)
        else { return nil }
        return try Data(contentsOf: url)
    }

    /// The copy folder the pasteboard's first file URL lives in.
    func clipboardCopyFolder(_ pasteboard: NSPasteboard) -> URL? {
        guard let string = pasteboard.pasteboardItems?.first?.string(forType: .fileURL),
              let url = URL(string: string)
        else { return nil }
        return url.deletingLastPathComponent()
    }

    /// A 400x300 Shot of the copy tests' two-tone capture, with the Comment asked for.
    func copyShot(in root: URL, comment: String) throws -> Shot.ID {
        try writeShot(
            in: root,
            pixelSize: CGSize(width: 400, height: 300),
            scale: 1,
            comment: comment,
            original: try twoTonePNG(
                CGSize(width: 400, height: 300),
                top: (0.2, 0.8, 0.35),
                bottom: (0, 0.48, 1)
            )
        )
    }

    /// The image on the pasteboard's first item, read back from its `public.file-url`.
    func copiedBitmap(_ pasteboard: NSPasteboard) throws -> Bitmap {
        guard let item = pasteboard.pasteboardItems?.first,
              let string = item.string(forType: .fileURL),
              let url = URL(string: string)
        else { throw FixtureError.badPNG }
        return try bitmap(Data(contentsOf: url))
    }

    /// Whether any pixel in these rows is dark enough to be band text on the band's background.
    func hasInk(_ image: Bitmap, rows: Range<Int>) -> Bool {
        for y in rows.clamped(to: 0..<image.height) {
            for x in 0..<image.width where isInk(image.pixel(x: x, y: y)) {
                return true
            }
        }
        return false
    }

    func isInk(_ pixel: (red: UInt8, green: UInt8, blue: UInt8)) -> Bool {
        pixel.red < 200 && pixel.green < 200 && pixel.blue < 200
    }

    /// The band's own light background, never the white of a capture.
    func isBandPaper(_ pixel: (red: UInt8, green: UInt8, blue: UInt8)) -> Bool {
        pixel.red >= 240 && pixel.red < 255 && pixel.blue < pixel.red
    }
}
