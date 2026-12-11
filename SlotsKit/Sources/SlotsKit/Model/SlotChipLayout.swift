import CoreGraphics

/// How wide a Slot's chip may be while it shows its name.
///
/// A chip shows its number, or the Slot's name while the pointer is on it. The name grows into
/// the room its row has left over and no further, so showing one never widens the row past its
/// sheet or card and never takes room from another button.
public enum SlotChipLayout {
    /// The width of the chip while it shows its name: `nameWidth`, or the room the row has left
    /// once every other item is drawn, whichever is smaller. `rowFixedWidth` is the row's width
    /// with this chip still showing its number, so its own `numberWidth` is part of that room.
    public static func hoveredWidth(
        nameWidth: CGFloat,
        numberWidth: CGFloat,
        rowWidth: CGFloat,
        rowFixedWidth: CGFloat
    ) -> CGFloat {
        max(numberWidth, min(nameWidth, rowWidth - (rowFixedWidth - numberWidth)))
    }
}
