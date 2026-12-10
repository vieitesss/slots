/// What the editor's own keys do. The rules hold no AppKit, so each one can be read and checked on
/// its own.
public enum EditorKey: Equatable, Sendable {
    /// `⌘C`.
    case copy
}

public enum EditorAction: Equatable, Sendable {
    /// Copy the Shot as the editor shows it, then Done: a new Shot files into the chosen Slot and
    /// the sheet leaves as Done leaves.
    case copyAndDone
    /// The key is not the editor's: it goes where it would have gone, which is the text view's own
    /// while the text being typed in has a selection.
    case none
}

public struct EditorKeyState: Equatable, Sendable {
    /// Whether the Comment, or a mark being typed in, has a selection: its own `⌘C` copies those
    /// letters rather than the Shot.
    public var hasSelectedText = false

    public init(hasSelectedText: Bool = false) {
        self.hasSelectedText = hasSelectedText
    }
}

public enum EditorKeyRules {
    public static func action(for key: EditorKey, in state: EditorKeyState) -> EditorAction {
        switch key {
        case .copy:
            state.hasSelectedText ? .none : .copyAndDone
        }
    }
}
