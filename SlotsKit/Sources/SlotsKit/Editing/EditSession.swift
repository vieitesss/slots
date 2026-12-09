import Foundation

/// A change the editor refuses outright, because the session's Shot cannot take it.
public enum EditError: Error, Equatable {
    /// Re-capture is for a saved Shot; the Shot is still pending in the Preview.
    case recaptureNeedsSavedShot(Shot.ID)
}

/// One editor session on one Shot, and the undo stack that lasts until the session ends.
///
/// Every model change goes through here: Markup, crop and Comment. Each change registers the whole
/// `Shot` from before it, so undo and redo put a complete value back (spec: Undo and Re-capture).
@MainActor
public final class EditSession {
    /// The name an ordinary change shows in the Undo menu.
    static let editActionName = "Edit"
    /// The name a Re-capture shows in the Undo menu, and the one the "Re-captured" chip looks for.
    static let recaptureActionName = "Re-capture"
    /// The name a Comment edit shows in the Undo menu, and the one `⌘Z` under a crop box looks for.
    static let commentActionName = "Comment"

    public let shotID: Shot.ID
    /// The session's one stack. The Comment text view types into it too.
    public let undoManager: UndoManager

    private let store: Store

    public init(shot: Shot.ID, store: Store, undoManager: UndoManager = UndoManager()) {
        self.shotID = shot
        self.store = store
        self.undoManager = undoManager
        // One step per model change, closed by `transition`, rather than one per run-loop event.
        undoManager.groupsByEvent = false
    }

    /// Applies one change to the Shot as its own undo step. A change that alters nothing is not a step.
    public func edit(_ change: (inout Shot) -> Void) {
        apply(change, actionName: Self.editActionName)
    }

    /// Applies one change to the Comment as its own undo step, under the Comment's name: while a
    /// crop box is drawn, `⌘Z` undoes the typing and never a Markup step under the box.
    public func editComment(_ change: (inout Shot) -> Void) {
        apply(change, actionName: Self.commentActionName)
    }

    /// Puts the change in the store as one undo step under `actionName`.
    private func apply(_ change: (inout Shot) -> Void, actionName: String) {
        guard var shot = store.shots[shotID] else { return }
        let before = shot
        change(&shot)
        guard shot != before else { return }
        transition(to: shot, undoingTo: before, actionName: actionName)
    }

    /// Replaces the capture with a fresh one: the Markup and the crop go, the Comment and the Shot's
    /// place in its Slot stay. One undo step that brings the old image, Markup and crop back.
    ///
    /// Re-capture is for a saved Shot only, so a pending one is refused before anything is written.
    public func recapture(png: Data, pixelSize: CGSize, scale: CGFloat) throws {
        guard store.library.pendingShot != shotID else { throw EditError.recaptureNeedsSavedShot(shotID) }
        guard var shot = store.shots[shotID] else { return }
        let before = shot
        // The image gets a name of its own, so the one it replaces stays for the undo.
        shot.original = try store.writeOriginal(png, for: shotID)
        shot.pixelSize = pixelSize
        shot.scale = scale
        shot.crop = nil
        shot.markup = Markup()
        transition(to: shot, undoingTo: before, actionName: Self.recaptureActionName)
    }

    /// Whether Re-capture is the last change, for the "Re-captured" chip.
    public var isRecaptured: Bool {
        undoManager.canUndo && undoManager.undoActionName == Self.recaptureActionName
    }

    /// Whether the step `⌘Z` would undo is a Comment edit: the only step a drawn crop box lets undo.
    public var isCommentUndoTop: Bool {
        undoManager.canUndo && undoManager.undoActionName == Self.commentActionName
    }

    /// Whether the step `⇧⌘Z` would redo is a Comment edit: the same rule, forwards.
    public var isCommentRedoTop: Bool {
        undoManager.canRedo && undoManager.redoActionName == Self.commentActionName
    }

    /// How an editor session ends.
    public enum End: Sendable, Equatable {
        /// Done. A new Shot is filed into `slot`; a saved Shot keeps its place.
        case done(intoSlot: Int)
        /// Discard: a new Shot's folder goes. A saved Shot keeps the edits it already has.
        case discard
        /// Quit: the folder waits for the next launch's cleanup, and a pending Shot is filed then.
        case quit
    }

    /// Ends the session: the stack goes, the Shot's write lands, and every image its `shot.json` no
    /// longer references goes with them. Until here the old image of a Re-capture is still needed.
    public func end(_ end: End) async throws {
        undoManager.removeAllActions()
        try await store.flush()
        // Only the session's own Shot is filed or discarded: another Shot's Preview is not this one.
        switch end {
        case .done(let slot) where store.library.pendingShot == shotID:
            try store.filePendingShot(into: slot)
        case .discard where store.library.pendingShot == shotID:
            try store.discardPendingShot()
        case .done, .discard, .quit:
            break
        }
        try store.cleanUnreferencedImages(shotID)
    }

    /// Puts `next` in the store and registers one undo step that goes back to `other`.
    private func transition(to next: Shot, undoingTo other: Shot, actionName: String) {
        store.updateShot(next)
        // Undo runs from the main actor, where the store and this session live.
        undoManager.beginUndoGrouping()
        undoManager.registerUndo(withTarget: self) { session in
            MainActor.assumeIsolated {
                session.transition(to: other, undoingTo: next, actionName: actionName)
            }
        }
        undoManager.setActionName(actionName)
        undoManager.endUndoGrouping()
    }
}
