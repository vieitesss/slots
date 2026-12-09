import CoreGraphics
import SlotsKit

/// A drag over the Shot in image points, and the mark it draws: Shift's constraints, a drag too
/// short to be a mark, where a point on the sheet lands in the image, and the box a selected
/// mark shows its outline in (spec 24, Markup stories 46-56).
///
/// Nothing here holds AppKit state: the canvas measures its drags in points and Shift with this,
/// and the editor hands what it returns to `EditSession`.
struct MarkupDraft: Equatable {
    /// A drag shorter than half an image point is a click, and draws nothing.
    static let minimumDrag: CGFloat = 0.5
    /// How far apart a freehand stroke keeps its points, so a slow drag stays a readable path.
    static let strokeStep: CGFloat = 1

    /// The tool that draws the mark.
    let tool: MarkupTool
    /// The drag's path in image points, from where it started. Freehand tools keep every step;
    /// the others only need where it ended.
    var path: [CGPoint]
    /// Whether Shift is held: a square, a circle, a 45° line or arrow, and a straight stroke.
    var isConstrained = false

    /// Where the drag started and where it is now.
    var start: CGPoint? { path.first }
    var end: CGPoint? { path.last }

    /// The mark the drag draws, or nothing when it draws none: a click, a shape with no width or
    /// no height, or a tool that draws no mark of its own (Text types in place, and Crop is its
    /// own mode).
    var kind: Mark.Kind? {
        switch tool {
        case .rectangle, .ellipse:
            guard let frame else { return nil }
            return tool == .rectangle ? .rect(frame: frame) : .ellipse(frame: frame)
        case .line, .arrow:
            guard let segment else { return nil }
            return tool == .line
                ? .line(from: segment.start, to: segment.end)
                : .arrow(from: segment.start, to: segment.end)
        case .pen:
            guard let points = strokePoints else { return nil }
            return .pen(points: points)
        case .highlighter:
            guard let points = strokePoints else { return nil }
            return .highlighter(points: points)
        case .loupe:
            guard let frame else { return nil }
            // The lens is round and sits inside the drag, centred on what it magnifies (story 55).
            let radius = min(frame.width, frame.height) / 2
            return .loupe(center: CGPoint(x: frame.midX, y: frame.midY), radius: radius)
        case .select, .text, .crop:
            return nil
        }
    }

    /// The frame the drag draws: from where it started to where it is, squared when Shift is
    /// held, and nothing when either side is too short to be a shape.
    var frame: CGRect? {
        guard let start, let end else { return nil }
        var (dx, dy) = (end.x - start.x, end.y - start.y)
        if isConstrained {
            let side = max(abs(dx), abs(dy))
            dx = dx < 0 ? -side : side
            dy = dy < 0 ? -side : side
        }
        let frame = CGRect(
            x: min(start.x, start.x + dx),
            y: min(start.y, start.y + dy),
            width: abs(dx),
            height: abs(dy)
        )
        guard frame.width >= Self.minimumDrag, frame.height >= Self.minimumDrag else { return nil }
        return frame
    }

    /// The line the drag draws: where it started and where it is, on the nearest of eight
    /// directions when Shift is held.
    var segment: (start: CGPoint, end: CGPoint)? {
        guard let start, let end else { return nil }
        let tip = isConstrained ? Self.snapped(from: start, to: end) : end
        guard hypot(tip.x - start.x, tip.y - start.y) >= Self.minimumDrag else { return nil }
        return (start, tip)
    }

    /// The points a freehand stroke draws: the drag's own path, or with Shift the straight line
    /// from where it started to where it is.
    var strokePoints: [CGPoint]? {
        if isConstrained {
            guard let segment else { return nil }
            return [segment.start, segment.end]
        }
        guard path.count > 1, Self.travelled(path) >= Self.minimumDrag else { return nil }
        return path
    }

    /// Where a point in the Shot's frame lands in image points, which is how a drag on the sheet
    /// becomes a mark on the Shot.
    static func imagePoint(_ point: CGPoint, viewSize: CGSize, imagePoints: CGSize) -> CGPoint {
        guard viewSize.width > 0, viewSize.height > 0 else { return .zero }
        return CGPoint(
            x: point.x * imagePoints.width / viewSize.width,
            y: point.y * imagePoints.height / viewSize.height
        )
    }

    /// The rect a mark's selection outline surrounds, in image points. A straight line's box has
    /// no thickness; the outline pads it.
    static func bounds(of kind: Mark.Kind) -> CGRect? {
        switch kind {
        case .rect(let frame), .ellipse(let frame), .text(_, let frame, _):
            return frame
        case .line(let from, let to), .arrow(let from, let to):
            return box(of: [from, to])
        case .pen(let points), .highlighter(let points):
            return box(of: points)
        case .loupe(let center, let radius):
            return CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            )
        }
    }

    /// A rect in image points, in the canvas's own points, where the canvas draws the Shot's
    /// cropped part at `viewSize`: the one mapping of a mark onto the sheet, which the canvas
    /// draws its outline and handles with and the editor places the style bar with.
    static func viewRect(
        _ rect: CGRect,
        viewSize: CGSize,
        crop: CGRect?,
        shotPoints: CGSize
    ) -> CGRect? {
        guard shotPoints.width > 0, shotPoints.height > 0 else { return nil }
        let scaleX = viewSize.width / shotPoints.width
        let scaleY = viewSize.height / shotPoints.height
        return CGRect(
            x: (rect.minX - (crop?.minX ?? 0)) * scaleX,
            y: (rect.minY - (crop?.minY ?? 0)) * scaleY,
            width: rect.width * scaleX,
            height: rect.height * scaleY
        )
    }

    /// Where a handle's point in image points lands in the canvas, which is a corner of a rect
    /// that has no size at all.
    static func viewPoint(
        _ point: CGPoint,
        viewSize: CGSize,
        crop: CGRect?,
        shotPoints: CGSize
    ) -> CGPoint? {
        viewRect(
            CGRect(origin: point, size: .zero),
            viewSize: viewSize,
            crop: crop,
            shotPoints: shotPoints
        )?.origin
    }

    /// `end` pulled onto the nearest 45° ray from `start`, keeping how far along that ray it lies.
    /// Shift's constraint while drawing a line or a stroke, and while resizing one by its end.
    static func snapped(from start: CGPoint, to end: CGPoint) -> CGPoint {
        let (dx, dy) = (end.x - start.x, end.y - start.y)
        guard hypot(dx, dy) > 0 else { return end }
        let step = CGFloat.pi / 4
        let angle = (atan2(dy, dx) / step).rounded() * step
        let along = dx * cos(angle) + dy * sin(angle)
        return CGPoint(x: start.x + cos(angle) * along, y: start.y + sin(angle) * along)
    }

    /// The whole way a freehand stroke travelled, so a stroke that loops back to where it started
    /// is still a stroke.
    private static func travelled(_ path: [CGPoint]) -> CGFloat {
        zip(path, path.dropFirst()).reduce(0) { length, pair in
            length + hypot(pair.1.x - pair.0.x, pair.1.y - pair.0.y)
        }
    }

    /// The smallest rect holding every point.
    private static func box(of points: [CGPoint]) -> CGRect? {
        guard let first = points.first else { return nil }
        return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { box, point in
            box.union(CGRect(origin: point, size: .zero))
        }
    }
}
