
/// A key the palette answers to.
///
/// It is what the palette's panel makes of one key press, with no AppKit in it, so which key does
/// what can be read and checked on its own.
public enum PaletteKey: Equatable, Sendable {
    /// `1`–`5`.
    case slot(Int)
    /// `↑`.
    case previous
    /// `↓`.
    case next
    /// `Space`.
    case toggleSelection
    /// `⌘↑` and `⌘↓`: -1 is towards the start of the Slot, +1 towards the end.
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

public enum PaletteAction: Equatable, Sendable {
    case viewSlot(Int)
    /// Moves the focus towards the start or the end of the Slot, and stops at the ends.
    case focus(Int)
    case toggleSelection
    /// `Esc` with selected Shots: the selection goes, and the panel stays.
    case clearSelection
    /// Moves the focused Shot `step` places within its Slot, and stops at the ends.
    case reorderShot(Int)
    /// Deletes the focused Shot, undoable from the toast or with `⌘Z`.
    case deleteShot
    case undoDelete
    case startRename
    case saveRename
    case cancelRename
    case confirmClearSlot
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

public struct PaletteKeyState: Equatable, Sendable {
    public var isCommentFocused = false
    public var isRenaming = false
    public var isConfirmingClear = false
    public var hasShot = false
    /// Whether Shots are selected in the stack, so `⌘C` copies them and `Esc` clears them first.
    public var hasSelection = false
    public var canCopySlot = false
    public var canUndoDelete = false

    public init(
        isCommentFocused: Bool = false,
        isRenaming: Bool = false,
        isConfirmingClear: Bool = false,
        hasShot: Bool = false,
        hasSelection: Bool = false,
        canCopySlot: Bool = false,
        canUndoDelete: Bool = false
    ) {
        self.isCommentFocused = isCommentFocused
        self.isRenaming = isRenaming
        self.isConfirmingClear = isConfirmingClear
        self.hasShot = hasShot
        self.hasSelection = hasSelection
        self.canCopySlot = canCopySlot
        self.canUndoDelete = canUndoDelete
    }
}

public enum PaletteKeyRules {
    public static func action(for key: PaletteKey, in state: PaletteKeyState) -> PaletteAction {
        if state.isRenaming {
            switch key {
            case .escape: return .cancelRename
            case .edit: return .saveRename
            case .settings: return .openSettings
            default: return .none
            }
        }
        if state.isConfirmingClear {
            switch key {
            case .escape: return .cancelClearSlot
            case .edit: return .confirmClearSlot
            default: return .none
            }
        }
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
            return state.hasShot ? .focus(-1) : .none
        case .next:
            return state.hasShot ? .focus(1) : .none
        case .toggleSelection:
            return state.hasShot ? .toggleSelection : .none
        case .reorder(let step):
            return state.hasShot ? .reorderShot(step) : .none
        case .delete:
            return state.hasShot ? .deleteShot : .none
        case .undo:
            return state.canUndoDelete ? .undoDelete : .none
        case .rename:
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
            return state.hasSelection ? .clearSelection : .close
        case .tab:
            return state.hasShot ? .focusComment : .none
        case .leaveComment:
            return .none
        }
    }

    public static func commentHint(isCommentFocused: Bool) -> String {
        isCommentFocused ? "↩" : "Tab"
    }

    public struct Hint: Equatable, Sendable {
        public let keys: String
        public let action: String
    }

    public static let hints: [Hint] = [
        Hint(keys: "1–5", action: "View Slot"),
        Hint(keys: "↑↓", action: "Go to Shot"),
        Hint(keys: "Space", action: "Select Shot"),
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
