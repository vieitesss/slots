import CoreGraphics

/// Where capture aims on a screen: the centre of a device pixel, not the boundary between two.
///
/// A guide is one device pixel wide and the `+` is three, so both land on whole pixels only from a
/// centre; on a boundary they are drawn across the pair they straddle and blur (spec 24, story 10).
public enum PixelGrid {
    /// `point`, in points from the screen's top-left corner, moved to the centre of the device
    /// pixel it falls in on a screen whose backing scale is `scale`. A point on a boundary belongs
    /// to the pixel it opens.
    public static func centre(of point: CGFloat, scale: CGFloat) -> CGFloat {
        ((point * scale - 0.5).rounded() + 0.5) / scale
    }
}
