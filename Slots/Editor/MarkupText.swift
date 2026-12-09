import CoreGraphics
import CoreText
import SlotsKit

/// A text mark's size and its one handle: the box the typed text needs, and how dragging that
/// handle scales the letters (spec 24, stories 53, 59, and Markup "Editing marks").
///
/// Nothing here holds AppKit state. The editor asks for a mark's box to place the field it types
/// in and to grow the box as the text is typed, and `MarkupEditing` asks what a drag on the handle
/// does to the font.
enum MarkupText {
    /// The room the renderer keeps inside a filled text mark's label, in image points: it draws
    /// the letters this far in, and fills the mark's frame behind them, so the box carries it on
    /// every side and the label stays snug. It mirrors `labelPadding` in `MarkupDrawing`.
    static let labelPadding: CGFloat = 4
    /// The corners of a filled text mark's label, in image points, which mirror the renderer's.
    static let labelCornerRadius: CGFloat = 4
    /// How wide a mark with nothing typed yet is, in image points: room for a caret half a letter
    /// wide, so a click with the Text tool has somewhere to type.
    static func caretRoom(fontSize: CGFloat) -> CGFloat {
        fontSize / 2
    }
    /// The smallest letters the handle drags to, and the largest: a mark never shrinks to nothing
    /// or grows past the Shot.
    static let minimumFontSize: CGFloat = 6
    static let maximumFontSize: CGFloat = 400

    /// The letters' size a new mark starts at: weight sets it (spec 24, story 53).
    static func fontSize(for weight: Weight) -> CGFloat {
        switch weight {
        case .thin: 12
        case .medium: 18
        case .thick: 28
        }
    }

    /// The box `text` takes at `fontSize`, in image points. A filled mark's box holds the label's
    /// room on every side, since that is where the renderer draws its letters and its colour.
    static func box(for text: String, fontSize: CGFloat, filled: Bool) -> CGSize {
        let room = filled ? labelPadding * 2 : 0
        return CGSize(
            width: max(line(of: text, at: fontSize).width, caretRoom(fontSize: fontSize)) + room,
            height: lineHeight(fontSize) + room
        )
    }

    /// The frame a text mark draws in at `origin`, which is where the click that placed it landed:
    /// the box grows down and right from there as the text is typed (spec 24, story 53).
    static func frame(
        for text: String,
        fontSize: CGFloat,
        at origin: CGPoint,
        filled: Bool
    ) -> CGRect {
        CGRect(origin: origin, size: box(for: text, fontSize: fontSize, filled: filled))
    }

    /// How far a filled label's letters are drawn inside its box: the renderer's own room, and
    /// none at all for an unfilled mark, whose letters start at the box's corner.
    static func textInset(filled: Bool) -> CGFloat {
        filled ? labelPadding : 0
    }

    /// The mark with its letters scaled by dragging its one handle to `point`. The corner the box
    /// grows from stays put and the mark's own `fontSize` scales, so the letters grow with the box
    /// (spec 24, Markup "Editing marks").
    static func scaled(_ kind: Mark.Kind, filled: Bool, to point: CGPoint) -> Mark.Kind {
        guard case .text(let text, let frame, let fontSize) = kind else { return kind }
        let scaled = fontScaling(frame, from: fontSize, draggedTo: point)
        return .text(
            text: text,
            frame: self.frame(for: text, fontSize: scaled, at: frame.origin, filled: filled),
            fontSize: scaled
        )
    }

    /// The letters' size a drag to `point` asks for: how far the box grew from the corner that
    /// stays, on whichever side grew more, kept between the smallest and the biggest letters.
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

    /// One line of `text` at `fontSize`, measured the way the renderer draws it: the system font,
    /// and the line's own typographic width.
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

    /// How tall one line is at `fontSize`: its ascent, descent, and leading, which is the room the
    /// letters take down the box.
    private static func lineHeight(_ fontSize: CGFloat) -> CGFloat {
        let font = renderFont(fontSize)
        return CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)
    }

    /// The font the renderer draws a text mark with: the system UI font at the mark's own size.
    private static func renderFont(_ fontSize: CGFloat) -> CTFont {
        CTFontCreateUIFontForLanguage(.system, fontSize, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
    }
}
