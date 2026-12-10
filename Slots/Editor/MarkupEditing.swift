import CoreGraphics
import SlotsKit

enum MarkupEditing {
    static let pickTolerance: CGFloat = 3
    static let highlighterTolerance: CGFloat = 12
    static let handleTolerance: CGFloat = 6

    enum Grip: Equatable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
        case start, end

        var isCorner: Bool {
            switch self {
            case .topLeft, .topRight, .bottomRight, .bottomLeft: true
            case .top, .right, .bottom, .left, .start, .end: false
            }
        }

        var isEnd: Bool {
            switch self {
            case .start, .end: true
            case .topLeft, .top, .topRight, .right, .bottomRight, .bottom, .bottomLeft, .left: false
            }
        }
    }

    struct Handle: Equatable {
        let grip: Grip
        let point: CGPoint
    }

    static func shown(_ markup: Markup, with previewMark: Mark?) -> Markup {
        guard let previewMark else { return markup }
        var shown = markup
        if let index = shown.marks.firstIndex(where: { $0.id == previewMark.id }) {
            shown.marks[index] = previewMark
        }
        return shown
    }

    static func pick(at point: CGPoint, in markup: Markup, tolerance: CGFloat) -> Mark.ID? {
        markup.marks.reversed().first { hits(point, $0, tolerance: tolerance) }?.id
    }

    private static func hits(_ point: CGPoint, _ mark: Mark, tolerance: CGFloat) -> Bool {
        switch mark.kind {
        case .rect(let frame):
            return (mark.style.filled && frame.contains(point))
                || distance(to: frame, from: point) <= tolerance
        case .ellipse(let frame):
            return (mark.style.filled && ellipse(frame).contains(point))
                || distance(toEllipse: frame, from: point) <= tolerance
        case .line(let from, let to), .arrow(let from, let to):
            return distance(to: (from, to), from: point) <= tolerance
        case .text(_, let frame, _):
            return frame.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        case .pen(let points):
            return near(points, point, tolerance: tolerance)
        case .highlighter(let points):
            return near(points, point, tolerance: max(tolerance, highlighterTolerance))
        case .loupe(let center, let radius):
            return hypot(point.x - center.x, point.y - center.y) <= radius + tolerance
        }
    }

    private static func near(_ points: [CGPoint], _ point: CGPoint, tolerance: CGFloat) -> Bool {
        zip(points, points.dropFirst()).contains { step in
            distance(to: step, from: point) <= tolerance
        }
    }

    static func handles(of kind: Mark.Kind) -> [Handle] {
        switch kind {
        case .rect(let frame), .ellipse(let frame):
            let grips: [Grip] = [.topLeft, .top, .topRight, .right, .bottomRight, .bottom, .bottomLeft, .left]
            return grips.map { Handle(grip: $0, point: gripPoint($0, of: frame)) }
        case .line(let from, let to), .arrow(let from, let to):
            return [Handle(grip: .start, point: from), Handle(grip: .end, point: to)]
        case .pen, .highlighter, .loupe:
            guard let frame = MarkupDraft.bounds(of: kind) else { return [] }
            let corners: [Grip] = [.topLeft, .topRight, .bottomRight, .bottomLeft]
            return corners.map { Handle(grip: $0, point: gripPoint($0, of: frame)) }
        case .text(_, let frame, _):
            return [Handle(grip: .bottomRight, point: CGPoint(x: frame.maxX, y: frame.maxY))]
        }
    }

    static func handle(at point: CGPoint, of kind: Mark.Kind, tolerance: CGFloat) -> Handle? {
        handles(of: kind)
            .map { ($0, distance(from: $0.point, to: point)) }
            .filter { $0.1 <= tolerance }
            .min { $0.1 < $1.1 }?
            .0
    }

    static func moved(_ kind: Mark.Kind, by delta: CGVector) -> Mark.Kind {
        func moved(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x + delta.dx, y: point.y + delta.dy)
        }
        switch kind {
        case .rect(let frame):
            return .rect(frame: frame.offsetBy(dx: delta.dx, dy: delta.dy))
        case .ellipse(let frame):
            return .ellipse(frame: frame.offsetBy(dx: delta.dx, dy: delta.dy))
        case .line(let from, let to):
            return .line(from: moved(from), to: moved(to))
        case .arrow(let from, let to):
            return .arrow(from: moved(from), to: moved(to))
        case .text(let text, let frame, let fontSize):
            return .text(
                text: text,
                frame: frame.offsetBy(dx: delta.dx, dy: delta.dy),
                fontSize: fontSize
            )
        case .pen(let points):
            return .pen(points: points.map(moved))
        case .highlighter(let points):
            return .highlighter(points: points.map(moved))
        case .loupe(let center, let radius):
            return .loupe(center: moved(center), radius: radius)
        }
    }

    static func resized(
        _ kind: Mark.Kind,
        grip: Grip,
        to point: CGPoint,
        isConstrained: Bool,
        filled: Bool
    ) -> Mark.Kind {
        switch kind {
        case .rect(let frame):
            return .rect(frame: resized(frame, grip: grip, to: point, isConstrained: isConstrained))
        case .ellipse(let frame):
            return .ellipse(frame: resized(frame, grip: grip, to: point, isConstrained: isConstrained))
        case .line(let from, let to):
            let ends = resized(from, to, grip: grip, to: point, isConstrained: isConstrained)
            return .line(from: ends.from, to: ends.to)
        case .arrow(let from, let to):
            let ends = resized(from, to, grip: grip, to: point, isConstrained: isConstrained)
            return .arrow(from: ends.from, to: ends.to)
        case .pen(let points):
            return .pen(points: scaled(points, of: kind, grip: grip, to: point, isConstrained: isConstrained))
        case .highlighter(let points):
            return .highlighter(
                points: scaled(points, of: kind, grip: grip, to: point, isConstrained: isConstrained)
            )
        case .loupe(let center, _):
            let radius = max(abs(point.x - center.x), abs(point.y - center.y))
            return .loupe(center: center, radius: radius)
        case .text:
            return MarkupText.scaled(kind, filled: filled, to: point)
        }
    }

    private static func resized(
        _ frame: CGRect,
        grip: Grip,
        to point: CGPoint,
        isConstrained: Bool
    ) -> CGRect {
        if isConstrained, grip.isCorner {
            return squared(from: gripPoint(opposite(grip), of: frame), to: point)
        }
        var (minX, maxX, minY, maxY) = (frame.minX, frame.maxX, frame.minY, frame.maxY)
        switch grip {
        case .topLeft:
            (minX, minY) = (point.x, point.y)
        case .top:
            minY = point.y
        case .topRight:
            (maxX, minY) = (point.x, point.y)
        case .right:
            maxX = point.x
        case .bottomRight:
            (maxX, maxY) = (point.x, point.y)
        case .bottom:
            maxY = point.y
        case .bottomLeft:
            (minX, maxY) = (point.x, point.y)
        case .left:
            minX = point.x
        case .start, .end:
            break
        }
        return CGRect(
            x: min(minX, maxX),
            y: min(minY, maxY),
            width: abs(maxX - minX),
            height: abs(maxY - minY)
        )
    }

    private static func resized(
        _ from: CGPoint,
        _ to: CGPoint,
        grip: Grip,
        to point: CGPoint,
        isConstrained: Bool
    ) -> (from: CGPoint, to: CGPoint) {
        switch grip {
        case .start:
            return (isConstrained ? MarkupDraft.snapped(from: to, to: point) : point, to)
        case .end:
            return (from, isConstrained ? MarkupDraft.snapped(from: from, to: point) : point)
        case .topLeft, .top, .topRight, .right, .bottomRight, .bottom, .bottomLeft, .left:
            return (from, to)
        }
    }

    private static func scaled(
        _ points: [CGPoint],
        of kind: Mark.Kind,
        grip: Grip,
        to point: CGPoint,
        isConstrained: Bool
    ) -> [CGPoint] {
        guard let box = MarkupDraft.bounds(of: kind) else { return points }
        let target = resized(box, grip: grip, to: point, isConstrained: isConstrained)
        return points.map { each in
            CGPoint(
                x: box.width > 0
                    ? target.minX + (each.x - box.minX) * target.width / box.width
                    : target.midX,
                y: box.height > 0
                    ? target.minY + (each.y - box.minY) * target.height / box.height
                    : target.midY
            )
        }
    }

    private static func squared(from anchor: CGPoint, to point: CGPoint) -> CGRect {
        let side = max(abs(point.x - anchor.x), abs(point.y - anchor.y))
        let width = point.x - anchor.x < 0 ? -side : side
        let height = point.y - anchor.y < 0 ? -side : side
        return CGRect(
            x: min(anchor.x, anchor.x + width),
            y: min(anchor.y, anchor.y + height),
            width: side,
            height: side
        )
    }

    private static func gripPoint(_ grip: Grip, of frame: CGRect) -> CGPoint {
        switch grip {
        case .topLeft: CGPoint(x: frame.minX, y: frame.minY)
        case .top: CGPoint(x: frame.midX, y: frame.minY)
        case .topRight: CGPoint(x: frame.maxX, y: frame.minY)
        case .right: CGPoint(x: frame.maxX, y: frame.midY)
        case .bottomRight: CGPoint(x: frame.maxX, y: frame.maxY)
        case .bottom: CGPoint(x: frame.midX, y: frame.maxY)
        case .bottomLeft: CGPoint(x: frame.minX, y: frame.maxY)
        case .left: CGPoint(x: frame.minX, y: frame.midY)
        case .start, .end: CGPoint(x: frame.midX, y: frame.midY)
        }
    }

    private static func opposite(_ grip: Grip) -> Grip {
        switch grip {
        case .topLeft: .bottomRight
        case .topRight: .bottomLeft
        case .bottomRight: .topLeft
        case .bottomLeft: .topRight
        case .top, .right, .bottom, .left, .start, .end: grip
        }
    }

    private static func distance(to frame: CGRect, from point: CGPoint) -> CGFloat {
        let (dx, dy) = (
            max(frame.minX - point.x, 0, point.x - frame.maxX),
            max(frame.minY - point.y, 0, point.y - frame.maxY)
        )
        guard dx == 0, dy == 0 else { return hypot(dx, dy) }
        return min(
            point.x - frame.minX,
            frame.maxX - point.x,
            point.y - frame.minY,
            frame.maxY - point.y
        )
    }

    private static func distance(toEllipse frame: CGRect, from point: CGPoint) -> CGFloat {
        let (rx, ry) = (frame.width / 2, frame.height / 2)
        guard rx > 0, ry > 0 else { return distance(to: frame, from: point) }
        let (dx, dy) = ((point.x - frame.midX) / rx, (point.y - frame.midY) / ry)
        let radius = hypot(dx, dy)
        guard radius > 0 else { return min(rx, ry) }
        let edge = CGPoint(x: frame.midX + dx / radius * rx, y: frame.midY + dy / radius * ry)
        return hypot(point.x - edge.x, point.y - edge.y)
    }

    private static func ellipse(_ frame: CGRect) -> CGPath {
        CGPath(ellipseIn: frame, transform: nil)
    }

    private static func distance(to step: (CGPoint, CGPoint), from point: CGPoint) -> CGFloat {
        let (start, end) = step
        let length = hypot(end.x - start.x, end.y - start.y)
        guard length > 0 else { return distance(from: start, to: point) }
        let along = ((point.x - start.x) * (end.x - start.x) + (point.y - start.y) * (end.y - start.y)) / (length * length)
        let on = CGPoint(
            x: start.x + min(max(along, 0), 1) * (end.x - start.x),
            y: start.y + min(max(along, 0), 1) * (end.y - start.y)
        )
        return distance(from: on, to: point)
    }

    private static func distance(from point: CGPoint, to other: CGPoint) -> CGFloat {
        hypot(point.x - other.x, point.y - other.y)
    }
}
