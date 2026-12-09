import Foundation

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
        guard var shot = store.shots[shotID] else { return }
        let before = shot
        change(&shot)
        guard shot != before else { return }
        transition(to: shot, undoingTo: before, actionName: Self.editActionName)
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
