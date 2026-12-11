import Foundation

/// A QR code's decoded payload, decided once: a link the browser opens, or text the pasteboard takes.
///
/// The decision is made here, not by each button, so the Preview, the editor and the palette label,
/// help and act on a code the same way.
public enum QRPayload: Equatable, Sendable {
    /// An address the default browser opens.
    case link(URL)
    /// Anything else, kept as it was read.
    case text(String)

    /// A payload that parses as an address with an `http` or `https` scheme is a link. Everything
    /// else — `file:`, `javascript:`, a mail address, plain words — is text, so it is never opened.
    public init(_ payload: String) {
        guard let url = URL(string: payload),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else {
            self = .text(payload)
            return
        }
        self = .link(url)
    }

    /// The decoded payload as a menu that lists several codes shows it.
    public var decoded: String {
        switch self {
        case .link(let url): url.absoluteString
        case .text(let text): text
        }
    }

    /// What the button that performs this payload says.
    public var title: String {
        switch self {
        case .link: "Open Link"
        case .text: "Copy QR"
        }
    }

    /// The symbol that button shows.
    public var systemImage: String {
        switch self {
        case .link: "link"
        case .text: "qrcode"
        }
    }

    /// The help text that says what the button does.
    public var help: String {
        switch self {
        case .link: "Open the link this Shot's QR code holds"
        case .text: "Copy the text this Shot's QR code holds"
        }
    }
}
