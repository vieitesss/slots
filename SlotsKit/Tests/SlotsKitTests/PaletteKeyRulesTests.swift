import XCTest

@testable import SlotsKit

final class PaletteKeyRulesTests: XCTestCase {
    private let browsing = PaletteKeyState(hasShot: true, canCopySlot: true)
    private let typing = PaletteKeyState(isCommentFocused: true, hasShot: true, canCopySlot: true)
    private let empty = PaletteKeyState()
    private let deleted = PaletteKeyState(hasShot: true, canCopySlot: true, canUndoDelete: true)
    private let renaming = PaletteKeyState(
        isRenaming: true,
        hasShot: true,
        canCopySlot: true,
        canUndoDelete: true
    )
    private let clearing = PaletteKeyState(
        isConfirmingClear: true,
        hasShot: true,
        canCopySlot: true,
        canUndoDelete: true
    )

    private func action(_ key: PaletteKey, _ state: PaletteKeyState) -> PaletteAction {
        PaletteKeyRules.action(for: key, in: state)
    }

    func testNumberKeysViewSlotsOneToFive() {
        for number in 1...5 {
            XCTAssertEqual(action(.slot(number), browsing), .viewSlot(number))
        }
        XCTAssertEqual(action(.slot(6), browsing), .none)
        XCTAssertEqual(action(.slot(0), browsing), .none)
    }

    func testTheArrowsMoveTheFocusEitherWay() {
        XCTAssertEqual(action(.previous, browsing), .focus(-1))
        XCTAssertEqual(action(.next, browsing), .focus(1))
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

    func testCopyCopiesTheShotAndNeedsOne() {
        XCTAssertEqual(action(.copy, browsing), .copyShot)
        XCTAssertEqual(action(.copy, empty), .none)
    }

    func testCopySlotNeedsAShotInTheSlot() {
        XCTAssertEqual(action(.copySlot, browsing), .copySlot)
        XCTAssertEqual(action(.copySlot, PaletteKeyState(hasShot: false, canCopySlot: false)), .none)
    }

    func testSpaceSelectsTheFocusedShotAndNeedsOne() {
        XCTAssertEqual(action(.toggleSelection, browsing), .toggleSelection)
        XCTAssertEqual(action(.toggleSelection, empty), .none)
    }

    func testSpaceIsTextFieldWhileTypingOrRenaming() {
        XCTAssertEqual(action(.toggleSelection, typing), .none)
        XCTAssertEqual(action(.toggleSelection, renaming), .none)
        XCTAssertEqual(action(.toggleSelection, clearing), .none)
    }

    func testEscapeClearsTheSelectionBeforeItCloses() {
        let selected = PaletteKeyState(hasShot: true, hasSelection: true, canCopySlot: true)
        XCTAssertEqual(action(.escape, selected), .clearSelection)
        XCTAssertEqual(action(.escape, PaletteKeyState(hasShot: true, canCopySlot: true)), .close)
    }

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

    func testReturnAndEscapeEndTheRenameAndTheFieldKeepsTheRest() {
        XCTAssertEqual(action(.edit, renaming), .saveRename)
        XCTAssertEqual(action(.escape, renaming), .cancelRename)
        for key in [
            PaletteKey.slot(1), .previous, .next, .delete, .keyHints, .undo, .rename, .copy,
            .tab, .leaveComment, .toggleSelection,
        ] {
            XCTAssertEqual(action(key, renaming), .none, "\(key) belongs to the field")
        }
        XCTAssertEqual(action(.settings, renaming), .openSettings)
    }

    func testTheConfirmationAnswersToReturnAndEscapeOnly() {
        XCTAssertEqual(action(.edit, clearing), .confirmClearSlot)
        XCTAssertEqual(action(.escape, clearing), .cancelClearSlot)
        for key in [
            PaletteKey.slot(2), .previous, .next, .delete, .keyHints, .undo, .rename, .copy,
            .copySlot, .tab, .toggleSelection,
        ] {
            XCTAssertEqual(action(key, clearing), .none, "\(key) waits for the confirmation")
        }
    }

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

    func testTheSingleKeyShortcutsAreTheFieldsWhileTyping() {
        for key in [PaletteKey.slot(1), .slot(5), .previous, .next, .keyHints, .toggleSelection] {
            XCTAssertEqual(action(key, typing), .none, "\(key) belongs to the field")
        }
    }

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
