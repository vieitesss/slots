
/// A key the palette answers to (spec 24, Palette, keys).
///
/// It is what the palette's panel makes of one key press, with no AppKit in it, so which key
/// does what can be read and checked on its own.
public enum PaletteKey: Equatable, Sendable {
    /// `1`–`5`.
    case slot(Int)
    /// `↑`.
    case previous
    /// `↓`.
    case next
    /// `Space`: marks the selected Shot, or takes its mark away.
    case toggleMark
    /// `⌘↑` and `⌘↓`: the Shot moves one step towards the start (-1) or the end (+1) of its Slot.
    case reorder(Int)
    /// `⌫`.
    case delete
    /// `⌘Z`.
    case undo
    /// `⌘R`.
    case rename
    /// `↩`.
    case edit
    /// `⌘C`.
    case copy
    /// `⌘⇧C`.
    case copySlot
    /// `⌘,`.
    case settings
    /// `?`.
    case keyHints
    /// `Esc`.
    case escape
    /// `Tab`.
    case tab
    /// `⌘↩`.
    case leaveComment
}

/// What one key press does.
public enum PaletteAction: Equatable, Sendable {
    case viewSlot(Int)
    /// Moves the selection towards the start or the end of the Slot, and stops at the ends.
    case select(Int)
    /// Marks the selected Shot, or takes its mark away.
    case toggleMark
    /// `Esc` with marks on the stack: the marks go, and the panel stays.
    case clearMarks
    /// Moves the selected Shot `step` places within its Slot, and stops at the ends.
    case reorderShot(Int)
    /// Deletes the selected Shot, undoable from the toast or with `⌘Z`.
    case deleteShot
    /// Brings back the Shot the toast is holding.
    case undoDelete
    /// `⌘R`: the viewed Slot is renamed in place on its chip.
    case startRename
    /// `↩` while renaming: the name is kept.
    case saveRename
    /// `Esc` while renaming: the name is left as it was.
    case cancelRename
    /// `↩` on the Clear Slot confirmation.
    case confirmClearSlot
    /// `Esc` on the Clear Slot confirmation.
    case cancelClearSlot
    case editShot
    case copyShot
    case copySlot
    case openSettings
    case toggleKeyHints
    case close
    case focusComment
    case leaveComment
    /// The key is not the palette's: it goes where it would have gone, which is the Comment
    /// field's own while it is being typed in.
    case none
}

/// What the palette's keys turn on: whether the Comment is being typed in or a Slot renamed,
/// whether Clear Slot is waiting for its answer, what the viewed Slot holds, and whether Shots
/// are marked.
public struct PaletteKeyState: Equatable, Sendable {
    public var isCommentFocused = false
    /// A chip holds the rename field, so the panel's single keys are off (spec 24, story 99).
    public var isRenaming = false
    /// The Clear Slot confirmation is up, so nothing else answers (spec 24, story 100).
    public var isConfirmingClear = false
    public var hasShot = false
    /// Whether Shots are marked in the stack, so `⌘C` copies them and `Esc` clears them first.
    public var hasMarks = false
    public var canCopySlot = false
    /// Whether a deleted Shot is still waiting in the toast, so `⌘Z` has something to bring back.
    public var canUndoDelete = false

    public init(
        isCommentFocused: Bool = false,
        isRenaming: Bool = false,
        isConfirmingClear: Bool = false,
        hasShot: Bool = false,
        hasMarks: Bool = false,
        canCopySlot: Bool = false,
        canUndoDelete: Bool = false
    ) {
        self.isCommentFocused = isCommentFocused
        self.isRenaming = isRenaming
        self.isConfirmingClear = isConfirmingClear
        self.hasShot = hasShot
        self.hasMarks = hasMarks
        self.canCopySlot = canCopySlot
        self.canUndoDelete = canUndoDelete
    }
}

/// Which key does what, given focus and the viewed Slot's state (spec 24, stories 91–95 and
/// 101–104).
public enum PaletteKeyRules {
    public static func action(for key: PaletteKey, in state: PaletteKeyState) -> PaletteAction {
        // A rename is the chip's field's: only the two ways to end it are the palette's, so a
        // digit or a letter is typed into the name instead of running a shortcut.
        if state.isRenaming {
            switch key {
            case .escape: return .cancelRename
            case .edit: return .saveRename
            case .settings: return .openSettings
            default: return .none
            }
        }
        // Clear Slot asks before it deletes, and until it is answered nothing else answers.
        if state.isConfirmingClear {
            switch key {
            case .escape: return .cancelClearSlot
            case .edit: return .confirmClearSlot
            default: return .none
            }
        }
        // While the Comment is being typed in, the field has the single-key shortcuts, `⌘C`
        // and `⌘Z`: only the ways out, and the keys that cannot be typed, are the palette's.
        // `↩` saves the Comment and closes the panel, `⇧↩` is the field's own new line, and
        // `Esc` leaves the field instead of closing the panel.
        if state.isCommentFocused {
            switch key {
            case .tab, .leaveComment, .escape: return .leaveComment
            case .edit: return .close
            case .copySlot: return state.canCopySlot ? .copySlot : .none
            case .settings: return .openSettings
            default: return .none
            }
        }
        switch key {
        case .slot(let number):
            return (1...Library.slotCount).contains(number) ? .viewSlot(number) : .none
        case .previous:
            return state.hasShot ? .select(-1) : .none
        case .next:
            return state.hasShot ? .select(1) : .none
        case .toggleMark:
            return state.hasShot ? .toggleMark : .none
        case .reorder(let step):
            return state.hasShot ? .reorderShot(step) : .none
        case .delete:
            return state.hasShot ? .deleteShot : .none
        case .undo:
            // With nothing deleted there is nothing to undo, so the key is nobody's.
            return state.canUndoDelete ? .undoDelete : .none
        case .rename:
            // A Slot without a name is renamed as readily as one with: both go through the field.
            return .startRename
        case .edit:
            return state.hasShot ? .editShot : .none
        case .copy:
            return state.hasShot ? .copyShot : .none
        case .copySlot:
            return state.canCopySlot ? .copySlot : .none
        case .settings:
            return .openSettings
        case .keyHints:
            return .toggleKeyHints
        case .escape:
            // The marks go before the panel does: they decide what Copy copies, so `Esc` puts
            // them back first and a second `Esc` closes (spec 24, Palette, marks).
            return state.hasMarks ? .clearMarks : .close
        case .tab:
            return state.hasShot ? .focusComment : .none
        case .leaveComment:
            return .none
        }
    }

    /// The Comment field's corner hint: `Tab` while nothing is being typed in it, `↩` while
    /// typing (spec 24, Palette, Comment field).
    public static func commentHint(isCommentFocused: Bool) -> String {
        isCommentFocused ? "↩" : "Tab"
    }

    /// One line of the key hints overlay: the keys, and what they do.
    public struct Hint: Equatable, Sendable {
        public let keys: String
        public let action: String
    }

    /// Every palette key, in the spec's key table's order (spec 24, story 101).
    public static let hints: [Hint] = [
        Hint(keys: "1–5", action: "View Slot"),
        Hint(keys: "↑↓", action: "Select Shot"),
        Hint(keys: "Space", action: "Mark Shot"),
        Hint(keys: "⌘↑ ⌘↓", action: "Reorder"),
        Hint(keys: "↩", action: "Edit"),
        Hint(keys: "⌘C", action: "Copy"),
        Hint(keys: "⌘⇧C", action: "Copy Slot"),
        Hint(keys: "⌫", action: "Delete"),
        Hint(keys: "⌘Z", action: "Undo"),
        Hint(keys: "⌘R", action: "Rename Slot"),
        Hint(keys: "⌘,", action: "Settings"),
        Hint(keys: "?", action: "Key hints"),
        Hint(keys: "Esc", action: "Close"),
    ]
}
