import AppKit

/// What the editor needs to take a Shot off the Preview's hands: where the card and its Shot
/// rested on screen, so the flight into the sheet starts on them (spec 24, Motion).
struct EditorHandover {
    /// The screen the card drew on, which is the screen the editor opens on.
    let screen: NSScreen
    /// The card's resting rect, in the stage's coordinates.
    let card: CGRect
    /// The Shot's resting rect inside the card, in the stage's coordinates.
    let shot: CGRect
}
