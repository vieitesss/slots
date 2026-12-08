import CoreGraphics
import CoreText
import Foundation

/// The Comment band a Copy draws below the image: drawn at copy time and never stored.
public struct CommentBand: Sendable, Equatable {
    /// The Comment as written; an empty one draws only the label.
    public var text: String
    /// The `x/y` line drawn first, or `nil` for a copy of a single Shot.
    public var label: String?

    public init(text: String, label: String? = nil) {
        self.text = text
        self.label = label
    }
}

extension CommentBand {
    /// The narrowest band a Copy draws; a narrower image is centred on it.
    static let minimumWidth: CGFloat = 800
    /// The font size follows the long edge so the Comment stays readable once a chat shrinks it.
    static let minimumFontSize: CGFloat = 32
    static let fontDivisor: CGFloat = 48

    /// Near-black on a light background, whatever the system appearance.
    private static let ink = CGColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)
    private static let paper = CGColor(srgbRed: 0.98, green: 0.98, blue: 0.97, alpha: 1)

    /// Whether there is anything to draw: a Comment of only whitespace is no Comment.
    /// A label alone is a band, so a Shot without a Comment still shows where it sits.
    var hasContent: Bool {
        label != nil || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The band's text: its own line breaks kept, the label line first when there is one.
    private var written: String {
        guard let label else { return text }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? label : label + "\n" + text
    }

    /// The image with the band drawn below it, at the image's own pixel resolution.
    ///
    /// The band is as wide as the image, or `minimumWidth` when the image is narrower, and then the
    /// image is centred on the band's background.
    func drawn(below image: CGImage) -> CGImage? {
        let imageWidth = CGFloat(image.width)
        let imageHeight = CGFloat(image.height)
        let fontSize = max(Self.minimumFontSize, max(imageWidth, imageHeight) / Self.fontDivisor)
        guard let font = Self.font(size: fontSize) else { return nil }
        let width = max(imageWidth, Self.minimumWidth)
        let padding = (fontSize * 3 / 4).rounded()
        let lines = Self.lines(written, font: font, wrapping: width - padding * 2)
        let lineHeight = Self.lineHeight(font)
        let bandHeight = padding * 2 + CGFloat(lines.count) * lineHeight
        let height = imageHeight + bandHeight

        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: Int(width),
                  height: Int(height),
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }

        // Points run from the top left, the same space the capture and its Markup are drawn in.
        context.interpolationQuality = .high
        context.translateBy(x: 0, y: height)
        context.scaleBy(x: 1, y: -1)
        context.setFillColor(Self.paper)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        context.saveGState()
        context.translateBy(x: (width - imageWidth) / 2, y: 0)
        drawUpright(image, in: context, size: CGSize(width: imageWidth, height: imageHeight))
        context.restoreGState()

        context.setFillColor(Self.ink)
        var top = imageHeight + padding
        for line in lines {
            Self.draw(line, at: CGPoint(x: padding, y: top), font: font, in: context)
            top += lineHeight
        }
        return context.makeImage()
    }

    /// SF Mono, or the closest mono the system has, so the Comment lines up as written.
    private static func font(size: CGFloat) -> CTFont? {
        for name in ["SFMono-Regular", "Menlo-Regular", "Courier"] {
            let font = CTFontCreateWithName(name as CFString, size, nil)
            if (CTFontCopyPostScriptName(font) as String) == name { return font }
        }
        return nil
    }

    private static func lineHeight(_ font: CTFont) -> CGFloat {
        (CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)).rounded(.up)
    }

    /// The Comment as drawn lines: its own line breaks kept, each long line wrapped, none truncated.
    private static func lines(_ text: String, font: CTFont, wrapping width: CGFloat) -> [CTLine] {
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: ink,
        ]
        var lines: [CTLine] = []
        for source in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let source = String(source)
            guard let attributed = CFAttributedStringCreate(
                nil,
                (source.isEmpty ? " " : source) as CFString,
                attributes as CFDictionary
            ) else { continue }
            // A blank line keeps the Comment's own spacing without drawing anything.
            if source.isEmpty {
                lines.append(CTLineCreateWithAttributedString(attributed))
                continue
            }
            let typesetter = CTTypesetterCreateWithAttributedString(attributed)
            let length = CFAttributedStringGetLength(attributed)
            var start = 0
            while start < length {
                // A line too narrow for even one glyph still takes one: nothing is truncated.
                let count = max(1, CTTypesetterSuggestLineBreak(typesetter, start, Double(width)))
                lines.append(CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count)))
                start += count
            }
        }
        return lines
    }

    private static func draw(_ line: CTLine, at origin: CGPoint, font: CTFont, in context: CGContext) {
        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: 1, y: -1)
        context.textPosition = CGPoint(x: 0, y: -CTFontGetAscent(font))
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
