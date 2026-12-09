/// What one click on the Menu bar icon opens (spec 24, Menu bar icon).
///
/// The button that was clicked decides, and the modifiers only add to it: AppKit rewrites a
/// `⌃`-click as a right-mouse click whose flags arrive with no `⌃` left in them, so a rule that
/// reads the modifiers alone sends that click to the palette.
public enum MenuBarClick: Equatable, Sendable {
    /// The button of the Menu bar icon that sent its action.
    public enum Button: Equatable, Sendable {
        case left
        case right
    }

    /// A left click opens the palette.
    case palette
    /// A right click, or a left click with `⌃` held, opens the menu.
    case menu

    public init(button: Button, controlHeld: Bool) {
        self = button == .right || controlHeld ? .menu : .palette
    }
}
