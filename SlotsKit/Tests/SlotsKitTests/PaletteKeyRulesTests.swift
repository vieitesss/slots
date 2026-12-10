import XCTest

@testable import SlotsKit

/// Which key does what in the palette, given focus and the viewed Slot's state (spec 24,
/// stories 91–95 and 101–104).
final class PaletteKeyRulesTests: XCTestCase {
    private let browsing = PaletteKeyState(hasShot: true, canCopySlot: true)
    private let typing = PaletteKeyState(isCommentFocused: true, hasShot: true, canCopySlot: true)
    private let empty = PaletteKeyState()
    /// A Shot has just been deleted: the toast is up, so `⌘Z` has something to bring back.
    private let deleted = PaletteKeyState(hasShot: true, canCopySlot: true, canUndoDelete: true)
    /// `⌘R` is down: the chip holds a text field.
    private let renaming = PaletteKeyState(
        isRenaming: true,
        hasShot: true,
        canCopySlot: true,
        canUndoDelete: true
    )
    /// Clear Slot is waiting for its confirmation.
    private let clearing = PaletteKeyState(
        isConfirmingClear: true,
        hasShot: true,
        canCopySlot: true,
        canUndoDelete: true
    )

    private func action(_ key: PaletteKey, _ state: PaletteKeyState) -> PaletteAction {
        PaletteKeyRules.action(for: key, in: state)
    }

    // MARK: - Browsing

    func testNumberKeysViewSlotsOneToFive() {
        for number in 1...5 {
            XCTAssertEqual(action(.slot(number), browsing), .viewSlot(number))
        }
        XCTAssertEqual(action(.slot(6), browsing), .none)
        XCTAssertEqual(action(.slot(0), browsing), .none)
    }

    func testTheArrowsSelectTheShotEitherWay() {
        XCTAssertEqual(action(.previous, browsing), .select(-1))
        XCTAssertEqual(action(.next, browsing), .select(1))
    }

    func testReturnOpensTheEditorOnlyWhenThereIsAShot() {
        XCTAssertEqual(action(.edit, browsing), .editShot)
        XCTAssertEqual(action(.edit, empty), .none)
    }

    func testTheArrowsDoNothingOnAnEmptySlot() {
        XCTAssertEqual(action(.previous, empty), .none)
        XCTAssertEqual(action(.next, empty), .none)
    }

    func testTabEntersTheCommentOnlyWhenThereIsAShot() {
        XCTAssertEqual(action(.tab, browsing), .focusComment)
        XCTAssertEqual(action(.tab, empty), .none)
    }

    // MARK: - Copy

    func testCopyCopiesTheShotAndNeedsOne() {
        XCTAssertEqual(action(.copy, browsing), .copyShot)
        XCTAssertEqual(action(.copy, empty), .none)
    }

    func testCopySlotNeedsAShotInTheSlot() {
        XCTAssertEqual(action(.copySlot, browsing), .copySlot)
        XCTAssertEqual(action(.copySlot, PaletteKeyState(hasShot: false, canCopySlot: false)), .none)
    }

    // MARK: - Marks

    func testSpaceMarksTheSelectedShotAndNeedsOne() {
        XCTAssertEqual(action(.toggleMark, browsing), .toggleMark)
        XCTAssertEqual(action(.toggleMark, empty), .none)
    }

    /// While text has the keys a space is a space: the Comment field's, and the rename field's.
    func testSpaceIsTextFieldWhileTypingOrRenaming() {
        XCTAssertEqual(action(.toggleMark, typing), .none)
        XCTAssertEqual(action(.toggleMark, renaming), .none)
        XCTAssertEqual(action(.toggleMark, clearing), .none)
    }

    func testEscapeClearsTheMarksBeforeItCloses() {
        let marked = PaletteKeyState(hasShot: true, hasMarks: true, canCopySlot: true)
        XCTAssertEqual(action(.escape, marked), .clearMarks)
        // The second Esc, with the marks gone, closes the panel as always.
        XCTAssertEqual(action(.escape, PaletteKeyState(hasShot: true, canCopySlot: true)), .close)
    }

    func testCopyCopiesTheMarksAsReadilyAsTheShot() {
        let marked = PaletteKeyState(hasShot: true, hasMarks: true, canCopySlot: true)
        XCTAssertEqual(action(.copy, marked), .copyShot)
        XCTAssertEqual(action(.copySlot, marked), .copySlot)
    }

    // MARK: - Slot management

    func testTheCommandArrowsReorderTheShotOneStepAndNeedOne() {
        XCTAssertEqual(action(.reorder(-1), browsing), .reorderShot(-1))
        XCTAssertEqual(action(.reorder(1), browsing), .reorderShot(1))
        XCTAssertEqual(action(.reorder(-1), empty), .none)
        XCTAssertEqual(action(.reorder(1), empty), .none)
    }

    func testDeleteNeedsAShotAndIsTheFieldsWhileTyping() {
        XCTAssertEqual(action(.delete, browsing), .deleteShot)
        XCTAssertEqual(action(.delete, empty), .none)
        XCTAssertEqual(action(.delete, typing), .none)
    }

    func testUndoNeedsADeletedShotAndIsTheFieldsWhileTyping() {
        XCTAssertEqual(action(.undo, deleted), .undoDelete)
        XCTAssertEqual(action(.undo, browsing), .none, "nothing to undo does nothing")
        XCTAssertEqual(action(.undo, typing), .none, "the Comment's own undo")
    }

    func testRenameNamesTheViewedSlotFromBrowsingOnly() {
        XCTAssertEqual(action(.rename, browsing), .startRename)
        XCTAssertEqual(action(.rename, empty), .startRename)
        XCTAssertEqual(action(.rename, typing), .none)
    }

    // MARK: - While a Slot is being renamed

    func testReturnAndEscapeEndTheRenameAndTheFieldKeepsTheRest() {
        XCTAssertEqual(action(.edit, renaming), .saveRename)
        XCTAssertEqual(action(.escape, renaming), .cancelRename)
        for key in [
            PaletteKey.slot(1), .previous, .next, .delete, .keyHints, .undo, .rename, .copy,
            .tab, .leaveComment, .toggleMark,
        ] {
            XCTAssertEqual(action(key, renaming), .none, "\(key) belongs to the field")
        }
        XCTAssertEqual(action(.settings, renaming), .openSettings)
    }

    // MARK: - While Clear Slot waits for its confirmation

    func testTheConfirmationAnswersToReturnAndEscapeOnly() {
        XCTAssertEqual(action(.edit, clearing), .confirmClearSlot)
        XCTAssertEqual(action(.escape, clearing), .cancelClearSlot)
        for key in [
            PaletteKey.slot(2), .previous, .next, .delete, .keyHints, .undo, .rename, .copy,
            .copySlot, .tab, .toggleMark,
        ] {
            XCTAssertEqual(action(key, clearing), .none, "\(key) waits for the confirmation")
        }
    }

    // MARK: - The panel's own keys

    func testEscapeClosesWhileNothingIsBeingTyped() {
        XCTAssertEqual(action(.escape, browsing), .close)
        XCTAssertEqual(action(.escape, empty), .close)
    }

    func testKeyHintsToggle() {
        XCTAssertEqual(action(.keyHints, browsing), .toggleKeyHints)
    }

    func testCommaOpensSettingsFromAnyState() {
        XCTAssertEqual(action(.settings, browsing), .openSettings)
        XCTAssertEqual(action(.settings, typing), .openSettings)
    }

    // MARK: - While the Comment is being typed in

    func testTheSingleKeyShortcutsAreTheFieldsWhileTyping() {
        for key in [PaletteKey.slot(1), .slot(5), .previous, .next, .keyHints, .toggleMark] {
            XCTAssertEqual(action(key, typing), .none, "\(key) belongs to the field")
        }
    }

    /// `↩` saves the Comment and closes the panel; `⇧↩` never reaches the rules, it is the
    /// field's own new line.
    func testReturnClosesThePanelWhileTyping() {
        XCTAssertEqual(action(.edit, typing), .close)
    }

    func testTheWaysOutOfTheCommentLeaveIt() {
        XCTAssertEqual(action(.leaveComment, typing), .leaveComment)
        XCTAssertEqual(action(.tab, typing), .leaveComment)
    }

    func testTheCommandKeysThatDoNotTypeStayThePanelsWhileTyping() {
        XCTAssertEqual(action(.copySlot, typing), .copySlot)
        XCTAssertEqual(action(.settings, typing), .openSettings)
    }

    /// `⌘C` in the Comment is the text view's, as `⌘Z` is: it copies the selected text, and the
    /// Shot is still copied once the field is left.
    func testCopyBelongsToTheFieldWhileTyping() {
        XCTAssertEqual(action(.copy, typing), .none)
        XCTAssertEqual(action(.copy, PaletteKeyState(isCommentFocused: true)), .none)
        XCTAssertEqual(action(.copy, browsing), .copyShot)
    }

    func testEscapeLeavesTheCommentInsteadOfClosing() {
        XCTAssertEqual(action(.escape, typing), .leaveComment)
    }

    func testCommandReturnDoesNothingWhileNothingIsBeingTyped() {
        XCTAssertEqual(action(.leaveComment, browsing), .none)
    }

    // MARK: - The hint and the hints overlay

    func testTheCommentHintNamesTheWayInAndOut() {
        XCTAssertEqual(PaletteKeyRules.commentHint(isCommentFocused: false), "Tab")
        XCTAssertEqual(PaletteKeyRules.commentHint(isCommentFocused: true), "↩")
    }

    func testTheHintsOverlayCarriesEveryPaletteKey() {
        XCTAssertEqual(
            PaletteKeyRules.hints.map(\.keys),
            ["1–5", "↑↓", "Space", "⌘↑ ⌘↓", "↩", "⌘C", "⌘⇧C", "⌫", "⌘Z", "⌘R", "⌘,", "?", "Esc"]
        )
    }
}
