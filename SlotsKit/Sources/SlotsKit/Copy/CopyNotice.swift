/// What a copy was of, so the pill it leaves says what landed (spec 24, Copy).
public enum CopyTarget: Equatable, Sendable {
    /// One Shot's image: the Preview's Copy, the editor's Copy, and the palette's Copy and
    /// Copy Image.
    case image
    /// A whole Slot, holding `images` Shots.
    case slot(Int)
    /// Several marked Shots of one Slot, one image each.
    case marked(Int)
    /// One Shot's Comment, as text.
    case comment
    /// Every Comment in a Slot, as text.
    case slotComments

    /// What the copy's pill says, once the Store's copy call has returned or thrown.
    ///
    /// A failure says only that it failed: naming what did not arrive helps nobody.
    public func notice(didCopy: Bool) -> CopyNotice {
        guard didCopy else { return CopyNotice(text: "Couldn't copy", didCopy: false) }
        let text = switch self {
        case .image: "Image copied"
        case .slot(let images) where images > 1: "Slot copied · \(images) images"
        case .slot: "Image copied"
        case .marked(let images): "\(images) images copied"
        case .comment: "Comment copied"
        case .slotComments: "Comments copied"
        }
        return CopyNotice(text: text, didCopy: true)
    }
}

/// The one line a copy leaves on screen, and whether it is good news (spec 24, Copy).
public struct CopyNotice: Equatable, Sendable {
    /// The pill's line: "Image copied", "Slot copied · 3 images", "3 images copied",
    /// "Comment copied", "Comments copied", or "Couldn't copy".
    public let text: String
    /// Whether the copy landed, which picks the pill's symbol.
    public let didCopy: Bool
}
