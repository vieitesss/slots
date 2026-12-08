import CoreGraphics
import Foundation

/// One captured image with its Markup and optional Comment.
///
/// The image itself is not held here: `original` names the file inside the
/// Shot's own folder under `Shots/`.
public struct Shot: Codable, Equatable, Sendable, Identifiable {
    public typealias ID = UUID

    public let id: ID
    public var captured: Date
    /// File name of the untouched capture, inside the Shot's folder.
    public var original: String
    /// Captured pixel resolution of `original`.
    public var pixelSize: CGSize
    /// Backing scale of the capture, as pixels per point.
    public var scale: CGFloat
    /// The non-destructive crop, in image points.
    public var crop: CGRect?
    public var markup: Markup
    public var comment: String

    public init(
        id: ID = UUID(),
        captured: Date = .now,
        original: String,
        pixelSize: CGSize,
        scale: CGFloat,
        crop: CGRect? = nil,
        markup: Markup = Markup(),
        comment: String = ""
    ) {
        self.id = id
        self.captured = captured
        self.original = original
        self.pixelSize = pixelSize
        self.scale = scale
        self.crop = crop
        self.markup = markup
        self.comment = comment
    }

    /// A Comment that is empty after trimming whitespace counts as no Comment.
    public var hasComment: Bool {
        !comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
