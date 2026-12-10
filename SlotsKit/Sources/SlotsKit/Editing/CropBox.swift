import CoreGraphics

/// The crop box the Crop tool draws over the whole image, in image points: what a press takes
/// hold of, and where a drag leaves the box.
///
/// Nothing here holds AppKit or SwiftUI state: the editor measures the pointer in the canvas's
/// points and hands image points here, so the same rules hold at any size the sheet draws the Shot.
public enum CropBox {
    /// The smallest box a drag leaves, in image points.
    public static let minimumSize: CGFloat = 16

    /// How near a corner a press takes the corner, and how near an edge it takes the edge, in
    /// points of the sheet.
    public static let cornerGrab: CGFloat = 14
    public static let edgeGrab: CGFloat = 7

    /// How far a press on the image outside the box has to travel before it draws a new box, in
    /// image points.
    public static let minimumDrag: CGFloat = 3

    public enum Grip: Equatable, Sendable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

        /// Whether the grip moves the box's left edge, which is the side a resize keeps still on
        /// the other side of.
        public var isLeft: Bool {
            self == .topLeft || self == .left || self == .bottomLeft
        }

        /// Whether the grip moves the box's top edge.
        public var isTop: Bool {
            self == .topLeft || self == .top || self == .topRight
        }
    }

    public enum Target: Equatable, Sendable {
        case grip(Grip)
        case move
        case newBox
    }

    /// What a press at `point` takes hold of.
    ///
    /// The grips come first, and the image's edge is not the end of them: the sheet keeps its room
    /// around the image so that a corner or an edge on the boundary is still caught there. A press
    /// in the rest of the room takes hold of nothing.
    public static func target(
        at point: CGPoint,
        of box: CGRect,
        in image: CGRect,
        cornerGrab: CGFloat = CropBox.cornerGrab,
        edgeGrab: CGFloat = CropBox.edgeGrab
    ) -> Target? {
        if let grip = corner(at: point, of: box, grab: cornerGrab) {
            return .grip(grip)
        }
        if let grip = edge(at: point, of: box, grab: edgeGrab) {
            return .grip(grip)
        }
        guard image.contains(point) else { return nil }
        return box.contains(point) ? .move : .newBox
    }

    /// The corner `point` is within `grab` of, in both directions. The nearest of them takes the
    /// press, so a box smaller than its grab squares answers with the corner under the pointer
    /// rather than with whichever corner comes first.
    private static func corner(at point: CGPoint, of box: CGRect, grab: CGFloat) -> Grip? {
        let corners: [(Grip, CGPoint)] = [
            (.topLeft, CGPoint(x: box.minX, y: box.minY)),
            (.topRight, CGPoint(x: box.maxX, y: box.minY)),
            (.bottomRight, CGPoint(x: box.maxX, y: box.maxY)),
            (.bottomLeft, CGPoint(x: box.minX, y: box.maxY)),
        ]
        return corners
            .filter { abs(point.x - $0.1.x) <= grab && abs(point.y - $0.1.y) <= grab }
            .map { ($0.0, hypot(point.x - $0.1.x, point.y - $0.1.y)) }
            .min { $0.1 < $1.1 }?
            .0
    }

    /// The edge `point` is within `grab` of, along the side's whole length. As with the corners, the
    /// nearest edge takes the press.
    private static func edge(at point: CGPoint, of box: CGRect, grab: CGFloat) -> Grip? {
        let spansX = (box.minX - grab)...(box.maxX + grab)
        let spansY = (box.minY - grab)...(box.maxY + grab)
        let edges: [(Grip, CGFloat, Bool)] = [
            (.top, abs(point.y - box.minY), spansX.contains(point.x)),
            (.bottom, abs(point.y - box.maxY), spansX.contains(point.x)),
            (.left, abs(point.x - box.minX), spansY.contains(point.y)),
            (.right, abs(point.x - box.maxX), spansY.contains(point.y)),
        ]
        return edges
            .filter { $0.2 && $0.1 <= grab }
            .min { $0.1 < $1.1 }?
            .0
    }

    /// The box after moving `grip` to `point`: that side follows the pointer and the other sides
    /// stay where they are. The box keeps `minimumSize` and never leaves the image.
    public static func resized(_ box: CGRect, grip: Grip, to point: CGPoint, in image: CGRect) -> CGRect {
        var edges = Edges(box)
        edges.move(grip, to: clamped(point, in: image))
        edges.growToMinimum(minimumSize(in: image), from: grip)
        return constrained(edges.rect, in: image)
    }

    /// A box as its four sides, so a drag moves the side it holds and leaves the others.
    private struct Edges {
        var minX: CGFloat
        var maxX: CGFloat
        var minY: CGFloat
        var maxY: CGFloat

        init(_ box: CGRect) {
            minX = box.minX
            maxX = box.maxX
            minY = box.minY
            maxY = box.maxY
        }

        var rect: CGRect {
            CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }

        mutating func move(_ grip: Grip, to point: CGPoint) {
            switch grip {
            case .topLeft:
                minX = point.x
                minY = point.y
            case .top:
                minY = point.y
            case .topRight:
                maxX = point.x
                minY = point.y
            case .right:
                maxX = point.x
            case .bottomRight:
                maxX = point.x
                maxY = point.y
            case .bottom:
                maxY = point.y
            case .bottomLeft:
                minX = point.x
                maxY = point.y
            case .left:
                minX = point.x
            }
        }

        /// A box too small grows on the grip's side, so the pointer stops and the side across
        /// from it holds still.
        mutating func growToMinimum(_ minimum: CGSize, from grip: Grip) {
            if maxX - minX < minimum.width {
                if grip.isLeft {
                    minX = maxX - minimum.width
                } else {
                    maxX = minX + minimum.width
                }
            }
            if maxY - minY < minimum.height {
                if grip.isTop {
                    minY = maxY - minimum.height
                } else {
                    maxY = minY + minimum.height
                }
            }
        }
    }

    public static func moved(_ box: CGRect, by delta: CGVector, in image: CGRect) -> CGRect {
        constrained(box.offsetBy(dx: delta.dx, dy: delta.dy), in: image)
    }

    /// The box a drag from `anchor` to `point` draws, in either direction, no smaller than
    /// `minimumSize` and never past the image's edge. A press that has not moved yet draws no box
    /// at all, so a click on the image never collapses the one that is there.
    public static func drawn(from anchor: CGPoint, to point: CGPoint, in image: CGRect) -> CGRect? {
        guard hypot(point.x - anchor.x, point.y - anchor.y) >= minimumDrag else { return nil }
        let anchor = clamped(anchor, in: image)
        let point = clamped(point, in: image)
        let minimum = minimumSize(in: image)
        var minX = min(anchor.x, point.x)
        var maxX = max(anchor.x, point.x)
        var minY = min(anchor.y, point.y)
        var maxY = max(anchor.y, point.y)
        // A drag too short to be a box grows away from the corner it started at.
        if maxX - minX < minimum.width {
            if point.x < anchor.x {
                minX = anchor.x - minimum.width
            } else {
                maxX = anchor.x + minimum.width
            }
        }
        if maxY - minY < minimum.height {
            if point.y < anchor.y {
                minY = anchor.y - minimum.height
            } else {
                maxY = anchor.y + minimum.height
            }
        }
        return constrained(
            CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY),
            in: image
        )
    }

    /// What the box saves: the box itself, or no crop at all when the box is the whole image, which
    /// is what Reset leaves behind.
    public static func crop(for box: CGRect, in image: CGRect) -> CGRect? {
        let box = box.intersection(image)
        guard !box.isNull, box.width > 0, box.height > 0, box != image else { return nil }
        return box
    }

    /// `point` pulled onto the image, which is where every drag ends: the box never holds a part of
    /// the image that is not there.
    private static func clamped(_ point: CGPoint, in image: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(point.x, image.minX), image.maxX),
            y: min(max(point.y, image.minY), image.maxY)
        )
    }

    private static func minimumSize(in image: CGRect) -> CGSize {
        CGSize(
            width: min(minimumSize, image.width),
            height: min(minimumSize, image.height)
        )
    }

    private static func constrained(_ rect: CGRect, in image: CGRect) -> CGRect {
        let width = min(rect.width, image.width)
        let height = min(rect.height, image.height)
        return CGRect(
            x: min(max(rect.minX, image.minX), image.maxX - width),
            y: min(max(rect.minY, image.minY), image.maxY - height),
            width: width,
            height: height
        )
    }
}
