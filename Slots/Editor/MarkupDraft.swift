import CoreGraphics
import SlotsKit

struct MarkupDraft: Equatable {
    static let minimumDrag: CGFloat = 0.5
    static let strokeStep: CGFloat = 1

    let tool: MarkupTool
    var path: [CGPoint]
    var isConstrained = false

    var start: CGPoint? { path.first }
    var end: CGPoint? { path.last }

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
            let radius = min(frame.width, frame.height) / 2
            return .loupe(center: CGPoint(x: frame.midX, y: frame.midY), radius: radius)
        case .select, .text, .crop:
            return nil
        }
    }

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

    var segment: (start: CGPoint, end: CGPoint)? {
        guard let start, let end else { return nil }
        let tip = isConstrained ? Self.snapped(from: start, to: end) : end
        guard hypot(tip.x - start.x, tip.y - start.y) >= Self.minimumDrag else { return nil }
        return (start, tip)
    }

    var strokePoints: [CGPoint]? {
        if isConstrained {
            guard let segment else { return nil }
            return [segment.start, segment.end]
        }
        guard path.count > 1, Self.travelled(path) >= Self.minimumDrag else { return nil }
        return path
    }

    static func imagePoint(_ point: CGPoint, viewSize: CGSize, imagePoints: CGSize) -> CGPoint {
        guard viewSize.width > 0, viewSize.height > 0 else { return .zero }
        return CGPoint(
            x: point.x * imagePoints.width / viewSize.width,
            y: point.y * imagePoints.height / viewSize.height
        )
    }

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

    static func snapped(from start: CGPoint, to end: CGPoint) -> CGPoint {
        let (dx, dy) = (end.x - start.x, end.y - start.y)
        guard hypot(dx, dy) > 0 else { return end }
        let step = CGFloat.pi / 4
        let angle = (atan2(dy, dx) / step).rounded() * step
        let along = dx * cos(angle) + dy * sin(angle)
        return CGPoint(x: start.x + cos(angle) * along, y: start.y + sin(angle) * along)
    }

    private static func travelled(_ path: [CGPoint]) -> CGFloat {
        zip(path, path.dropFirst()).reduce(0) { length, pair in
            length + hypot(pair.1.x - pair.0.x, pair.1.y - pair.0.y)
        }
    }

    private static func box(of points: [CGPoint]) -> CGRect? {
        guard let first = points.first else { return nil }
        return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { box, point in
            box.union(CGRect(origin: point, size: .zero))
        }
    }
}
