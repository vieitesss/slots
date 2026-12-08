import CoreGraphics
import Foundation

/// The marks drawn over a Shot's image, back to front.
///
/// Every coordinate is in image points; the image itself is never changed.
public struct Markup: Codable, Equatable, Sendable {
    public var marks: [Mark]

    public init(marks: [Mark] = []) {
        self.marks = marks
    }
}

/// One editable mark. Its kind carries the geometry.
public struct Mark: Codable, Equatable, Sendable, Identifiable {
    public typealias ID = UUID

    public let id: ID
    public var kind: Kind
    public var style: Style

    public init(id: ID = UUID(), kind: Kind, style: Style = Style()) {
        self.id = id
        self.kind = kind
        self.style = style
    }
}

extension Mark {
    /// A mark's kind, with its geometry in image points.
    public enum Kind: Codable, Equatable, Sendable {
        case rect(frame: CGRect)
        case ellipse(frame: CGRect)
        case line(from: CGPoint, to: CGPoint)
        case arrow(from: CGPoint, to: CGPoint)
        /// The frame is the text's box; `fontSize` is its own so the text handle can scale it freely.
        case text(text: String, frame: CGRect, fontSize: CGFloat)
        /// A freehand stroke.
        case pen(points: [CGPoint])
        /// A wide translucent freehand stroke.
        case highlighter(points: [CGPoint])
        /// A round lens centred on what it magnifies; the zoom is in the style.
        case loupe(center: CGPoint, radius: CGFloat)
    }

    /// How a mark is drawn. Each tool remembers its own style.
    public struct Style: Codable, Equatable, Sendable {
        public var ink: Ink
        public var weight: Weight
        /// Only rects, ellipses, and text are ever filled; other kinds leave this alone.
        public var filled: Bool
        /// Only loupes use the zoom; other kinds leave it alone.
        public var zoom: Zoom

        public init(ink: Ink = .red, weight: Weight = .medium, filled: Bool = false, zoom: Zoom = .x2) {
            self.ink = ink
            self.weight = weight
            self.filled = filled
            self.zoom = zoom
        }
    }
}

public enum Ink: String, Codable, CaseIterable, Sendable {
    case red, orange, yellow, green, blue, purple, black, white
}

/// How thick a mark is drawn; it only picks a text mark's starting `fontSize`.
public enum Weight: String, Codable, CaseIterable, Sendable {
    case thin, medium, thick
}

/// How much a loupe magnifies what is under its centre.
public enum Zoom: Double, Codable, CaseIterable, Sendable {
    case x1_5 = 1.5
    case x2 = 2
    case x3 = 3
    case x4 = 4
}
