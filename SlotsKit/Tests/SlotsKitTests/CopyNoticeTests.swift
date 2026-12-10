import Testing

@testable import SlotsKit

/// The pill a copy leaves says whether it landed, and what landed (spec 24, Copy).
struct CopyNoticeTests {
    @Test func aShotCopySaysTheImageIsCopied() {
        let notice = CopyTarget.image.notice(didCopy: true)
        #expect(notice.text == "Image copied")
        #expect(notice.didCopy)
    }

    @Test func aSlotOfOneShotCopiesAsAnImage() {
        #expect(CopyTarget.slot(1).notice(didCopy: true).text == "Image copied")
    }

    @Test func aSlotSaysHowManyImagesItCopied() {
        #expect(CopyTarget.slot(3).notice(didCopy: true).text == "Slot copied · 3 images")
        #expect(CopyTarget.slot(5).notice(didCopy: true).text == "Slot copied · 5 images")
    }

    @Test func aCopyOfMarkedShotsSaysHowManyImagesItCopied() {
        #expect(CopyTarget.marked(2).notice(didCopy: true).text == "2 images copied")
        #expect(CopyTarget.marked(4).notice(didCopy: true).text == "4 images copied")
    }

    @Test func aCommentCopySaysSo() {
        #expect(CopyTarget.comment.notice(didCopy: true).text == "Comment copied")
    }

    @Test func aSlotOfCommentsSaysComments() {
        #expect(CopyTarget.slotComments.notice(didCopy: true).text == "Comments copied")
    }

    @Test(arguments: [CopyTarget.image, .slot(1), .slot(4), .marked(3), .comment, .slotComments])
    func aFailedCopyNeverNamesWhatItCouldNotCopy(target: CopyTarget) {
        let notice = target.notice(didCopy: false)
        #expect(notice.text == "Couldn't copy")
        #expect(!notice.didCopy)
    }
}
