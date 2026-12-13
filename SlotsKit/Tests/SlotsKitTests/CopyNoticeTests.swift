import Testing

@testable import SlotsKit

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
        #expect(CopyTarget.selected(2).notice(didCopy: true).text == "2 images copied")
        #expect(CopyTarget.selected(4).notice(didCopy: true).text == "4 images copied")
    }

    @Test func aCommentCopySaysSo() {
        #expect(CopyTarget.comment.notice(didCopy: true).text == "Comment copied")
    }

    @Test func aSlotOfCommentsSaysComments() {
        #expect(CopyTarget.slotComments.notice(didCopy: true).text == "Comments copied")
    }

    @Test func aCopiedQRSaysSo() {
        #expect(CopyTarget.qr.notice(didCopy: true).text == "QR copied")
    }

    @Test(arguments: [CopyTarget.image, .slot(1), .slot(4), .selected(3), .comment, .slotComments])
    func aFailedCopyNeverNamesWhatItCouldNotCopy(target: CopyTarget) {
        let notice = target.notice(didCopy: false)
        #expect(notice.text == "Couldn't copy")
        #expect(!notice.didCopy)
    }
}
