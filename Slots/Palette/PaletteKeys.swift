import SlotsKit

/// A key the palette answers to (spec 24, Palette, keys).
///
/// It is what the palette's panel makes of one key press, with no AppKit in it, so which key
/// does what can be read and checked on its own.
enum PaletteKey: Equatable {
    /// `1`–`5`.
    case slot(Int)
    /// `↑`.
    case previous
    /// `↓`.
    case next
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
enum PaletteAction: Equatable {
    case viewSlot(Int)
    /// Moves the selection towards the start or the end of the Slot, and stops at the ends.
    case select(Int)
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

/// What the palette's keys turn on: whether the Comment is being typed in, and what the viewed
/// Slot holds.
struct PaletteKeyState: Equatable {
    var isCommentFocused = false
    var hasShot = false
    var canCopySlot = false
}

/// Which key does what, given focus and the viewed Slot's state (spec 24, stories 91–95 and
/// 101–104).
enum PaletteKeyRules {
    static func action(for key: PaletteKey, in state: PaletteKeyState) -> PaletteAction {
        // While the Comment is being typed in, the field has the single-key shortcuts and `⌘Z`:
        // only the ways out are the palette's, and `Esc` leaves the field instead of closing the
        // panel. The panel's own `⌘` keys are not typing, so they stay the palette's.
        if state.isCommentFocused {
            switch key {
            case .tab, .leaveComment, .escape: return .leaveComment
            case .copy: return state.hasShot ? .copyShot : .none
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
            return .close
        case .tab:
            return state.hasShot ? .focusComment : .none
        case .leaveComment:
            return .none
        }
    }

    /// The Comment field's corner hint: `Tab` while nothing is being typed in it, `⌘↩` while
    /// typing (spec 24, Palette, Comment field).
    static func commentHint(isCommentFocused: Bool) -> String {
        isCommentFocused ? "⌘↩" : "Tab"
    }

    /// One line of the key hints overlay: the keys, and what they do.
    struct Hint: Equatable {
        let keys: String
        let action: String
    }

    /// Every palette key, in the spec's key table's order (spec 24, story 101).
    static let hints: [Hint] = [
        Hint(keys: "1–5", action: "View Slot"),
        Hint(keys: "↑↓", action: "Select Shot"),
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
