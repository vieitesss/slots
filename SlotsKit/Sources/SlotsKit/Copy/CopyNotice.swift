public enum CopyTarget: Equatable, Sendable {
    case image
    case slot(Int)
    case selected(Int)
    case comment
    case slotComments
    case qr

    public func notice(didCopy: Bool) -> CopyNotice {
        guard didCopy else { return CopyNotice(text: "Couldn't copy", didCopy: false) }
        let text = switch self {
        case .image: "Image copied"
        case .slot(let images) where images > 1: "Slot copied · \(images) images"
        case .slot: "Image copied"
        case .selected(let images): "\(images) images copied"
        case .comment: "Comment copied"
        case .slotComments: "Comments copied"
        case .qr: "QR copied"
        }
        return CopyNotice(text: text, didCopy: true)
    }
}

public struct CopyNotice: Equatable, Sendable {
    public let text: String
    public let didCopy: Bool
}
