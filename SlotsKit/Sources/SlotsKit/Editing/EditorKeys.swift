/// What the editor's own keys do, with no AppKit in them, so that a key's rule can be read and
/// checked on its own (spec 24, Editor, keys).
public enum EditorKey: Equatable, Sendable {
    /// `⌘C`.
    case copy
}

/// What one key press does.
public enum EditorAction: Equatable, Sendable {
    /// Copy the Shot as the editor shows it, then Done: a new Shot files into the chosen Slot and
    /// the sheet leaves as Done leaves.
    case copyAndDone
    /// The key is not the editor's: it goes where it would have gone, which is the text view's own
    /// while the text being typed in has a selection.
    case none
}

/// What the editor's keys turn on: whether the text they type into holds a selection.
public struct EditorKeyState: Equatable, Sendable {
    /// Whether the Comment, or a mark being typed in, has a selection: its own `⌘C` copies those
    /// letters rather than the Shot (spec 24, story 41).
    public var hasSelectedText = false

    public init(hasSelectedText: Bool = false) {
        self.hasSelectedText = hasSelectedText
    }
}

/// Which key does what, given the text being typed in (spec 24, stories 41 and 68).
public enum EditorKeyRules {
    public static func action(for key: EditorKey, in state: EditorKeyState) -> EditorAction {
        switch key {
        case .copy:
            // As `⌘Z` defers to the field it types into, `⌘C` defers to it while it holds a
            // selection: the letters are what the copy is for.
            state.hasSelectedText ? .none : .copyAndDone
        }
    }
}
