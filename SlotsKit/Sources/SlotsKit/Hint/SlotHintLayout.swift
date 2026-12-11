import CoreGraphics

/// Which side of a Slot's chip its name hint hangs on.
public enum SlotHintPlacement: Sendable {
    /// Over the chip, for a chip low on the screen with room above it.
    case above
    /// Under the chip, so the hint covers no chip and can leave the window that holds the chip.
    case below
}

/// Where a Slot's name hint sits, in AppKit's screen space: the origin is the bottom-left corner
/// of the main display and y grows up.
///
/// The hint hangs off the chip's leading edge and grows away from it, so it covers neither the
/// chip nor its neighbours. Nothing here clamps the hint to the window that holds the chip: it
/// draws in a panel of its own, so it may hang past that window's edge.
public enum SlotHintLayout {
    /// The clear space the hint keeps between itself and the chip. On the `.below` side the
    /// callout's arrow reaches back through it, so its box still starts clear of the chip.
    public static let gap: CGFloat = 6

    public static func frame(
        forChip chip: CGRect,
        hintSize size: CGSize,
        placement: SlotHintPlacement
    ) -> CGRect {
        let y: CGFloat = switch placement {
        case .above: chip.maxY + gap
        case .below: chip.minY - gap - size.height
        }
        return CGRect(x: chip.minX, y: y, width: size.width, height: size.height)
    }
}
