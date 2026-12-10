/// What one click on the Menu bar icon opens.
///
/// The button that was clicked decides, and the modifiers only add to it: AppKit rewrites a
/// `⌃`-click as a right-mouse click whose flags arrive with no `⌃` left in them, so a rule that
/// reads the modifiers alone sends that click to the palette.
public enum MenuBarClick: Equatable, Sendable {
    public enum Button: Equatable, Sendable {
        case left
        case right
    }

    case palette
    case menu

    public init(button: Button, controlHeld: Bool) {
        self = button == .right || controlHeld ? .menu : .palette
    }
}
