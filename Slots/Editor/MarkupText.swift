import CoreGraphics
import CoreText
import SlotsKit

enum MarkupText {
    static let labelPadding: CGFloat = 4
    static let labelCornerRadius: CGFloat = 4
    static func caretRoom(fontSize: CGFloat) -> CGFloat {
        fontSize / 2
    }
    static let minimumFontSize: CGFloat = 6
    static let maximumFontSize: CGFloat = 400

    static func fontSize(for weight: Weight) -> CGFloat {
        switch weight {
        case .thin: 12
        case .medium: 18
        case .thick: 28
        }
    }

    static func box(for text: String, fontSize: CGFloat, filled: Bool) -> CGSize {
        let room = filled ? labelPadding * 2 : 0
        return CGSize(
            width: max(line(of: text, at: fontSize).width, caretRoom(fontSize: fontSize)) + room,
            height: lineHeight(fontSize) + room
        )
    }

    static func frame(
        for text: String,
        fontSize: CGFloat,
        at origin: CGPoint,
        filled: Bool
    ) -> CGRect {
        CGRect(origin: origin, size: box(for: text, fontSize: fontSize, filled: filled))
    }

    static func textInset(filled: Bool) -> CGFloat {
        filled ? labelPadding : 0
    }

    static func scaled(_ kind: Mark.Kind, filled: Bool, to point: CGPoint) -> Mark.Kind {
        guard case .text(let text, let frame, let fontSize) = kind else { return kind }
        let scaled = fontScaling(frame, from: fontSize, draggedTo: point)
        return .text(
            text: text,
            frame: self.frame(for: text, fontSize: scaled, at: frame.origin, filled: filled),
            fontSize: scaled
        )
    }

    private static func fontScaling(
        _ frame: CGRect,
        from fontSize: CGFloat,
        draggedTo point: CGPoint
    ) -> CGFloat {
        guard frame.width > 0, frame.height > 0 else { return fontSize }
        let growth = max(
            (point.x - frame.minX) / frame.width,
            (point.y - frame.minY) / frame.height
        )
        return min(max(fontSize * growth, minimumFontSize), maximumFontSize)
    }

    private static func line(of text: String, at fontSize: CGFloat) -> CGSize {
        guard !text.isEmpty else { return CGSize(width: 0, height: lineHeight(fontSize)) }
        let attributes: [CFString: Any] = [kCTFontAttributeName: renderFont(fontSize)]
        guard let attributed = CFAttributedStringCreate(
            nil,
            text as CFString,
            attributes as CFDictionary
        ) else { return CGSize(width: 0, height: lineHeight(fontSize)) }
        let line = CTLineCreateWithAttributedString(attributed)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        return CGSize(width: CGFloat(width), height: lineHeight(fontSize))
    }

    private static func lineHeight(_ fontSize: CGFloat) -> CGFloat {
        let font = renderFont(fontSize)
        return CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)
    }

    private static func renderFont(_ fontSize: CGFloat) -> CTFont {
        CTFontCreateUIFontForLanguage(.system, fontSize, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
    }
}
