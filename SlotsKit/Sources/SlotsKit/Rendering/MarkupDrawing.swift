import CoreGraphics
import CoreText

/// The highlighter is translucent so what it covers stays readable.
private let highlighterAlpha: CGFloat = 0.4
/// A filled text label's corners, in image points.
private let labelCornerRadius: CGFloat = 4
/// A filled text label's padding, in image points.
private let labelPadding: CGFloat = 4

extension Markup {
    /// Draws every mark, back to front, in image points with the origin at the top left.
    ///
    /// This is the one drawing of Markup. The editor's `Canvas` calls it through
    /// `withCGContext`, and `Renderer` draws it into the flattened image.
    ///
    /// A Loupe magnifies the capture under it, so it needs the capture and its size in points;
    /// without them it draws only its ring.
    public func draw(in context: CGContext, magnifying image: CGImage? = nil, imageSize: CGSize = .zero) {
        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for mark in marks {
            draw(mark, in: context, magnifying: image, imageSize: imageSize)
        }
        context.restoreGState()
    }
}

/// Draws a capture upright in a context whose points run from the top left.
public func drawUpright(_ image: CGImage, in context: CGContext, size: CGSize) {
    context.saveGState()
    context.translateBy(x: 0, y: size.height)
    context.scaleBy(x: 1, y: -1)
    context.draw(image, in: CGRect(origin: .zero, size: size))
    context.restoreGState()
}

private extension Markup {
    func draw(_ mark: Mark, in context: CGContext, magnifying image: CGImage?, imageSize: CGSize) {
        let style = mark.style
        let width = style.weight.strokeWidth
        context.setStrokeColor(style.ink.color)
        context.setFillColor(style.ink.color)
        context.setLineWidth(width)

        switch mark.kind {
        case .rect(let frame):
            // A filled shape is opaque: that is what makes a rectangle redaction.
            if style.filled { context.fill(frame) } else { context.stroke(frame) }
        case .ellipse(let frame):
            if style.filled { context.fillEllipse(in: frame) } else { context.strokeEllipse(in: frame) }
        case .line(let from, let to):
            context.strokeLineSegments(between: [from, to])
        case .arrow(let from, let to):
            drawArrow(from: from, to: to, width: width, in: context)
        case .text(let text, let frame, let fontSize):
            drawText(text, in: frame, fontSize: fontSize, style: style, in: context)
        case .pen(let points):
            drawStroke(points, in: context)
        case .highlighter(let points):
            context.saveGState()
            context.setAlpha(highlighterAlpha)
            context.setLineWidth(style.weight.highlighterWidth)
            drawStroke(points, in: context)
            context.restoreGState()
        case .loupe(let center, let radius):
            drawLoupe(center: center, radius: radius, style: style, magnifying: image, imageSize: imageSize, in: context)
        }
    }

    func drawStroke(_ points: [CGPoint], in context: CGContext) {
        guard let first = points.first else { return }
        context.beginPath()
        context.move(to: first)
        for point in points.dropFirst() {
            context.addLine(to: point)
        }
        context.strokePath()
    }

    func drawArrow(from: CGPoint, to: CGPoint, width: CGFloat, in context: CGContext) {
        context.strokeLineSegments(between: [from, to])
        let angle = atan2(to.y - from.y, to.x - from.x)
        let length = max(10, width * 2.5)
        let spread = CGFloat.pi / 5
        context.beginPath()
        context.move(to: to)
        context.addLine(to: CGPoint(x: to.x - length * cos(angle - spread), y: to.y - length * sin(angle - spread)))
        context.addLine(to: CGPoint(x: to.x - length * cos(angle + spread), y: to.y - length * sin(angle + spread)))
        context.closePath()
        context.fillPath()
    }

    /// The mark's own font size, so the text handle scales the letters and not the label.
    func drawText(_ text: String, in frame: CGRect, fontSize: CGFloat, style: Mark.Style, in context: CGContext) {
        guard !text.isEmpty else { return }
        let font = CTFontCreateUIFontForLanguage(.system, fontSize, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: style.filled ? style.ink.contrastColor : style.ink.color,
        ]
        guard let attributed = CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary) else { return }
        let line = CTLineCreateWithAttributedString(attributed)
        var ascent: CGFloat = 0
        CTLineGetTypographicBounds(line, &ascent, nil, nil)

        context.saveGState()
        if style.filled {
            context.setFillColor(style.ink.color)
            context.addPath(CGPath(roundedRect: frame, cornerWidth: labelCornerRadius, cornerHeight: labelCornerRadius, transform: nil))
            context.fillPath()
        }
        // The context runs from the top left, so the letters are drawn in their own upright space.
        context.translateBy(x: frame.minX + (style.filled ? labelPadding : 0), y: frame.minY)
        context.scaleBy(x: 1, y: -1)
        context.textPosition = CGPoint(x: 0, y: -ascent)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    /// What is under the centre, at the mark's zoom, inside a round lens.
    func drawLoupe(
        center: CGPoint,
        radius: CGFloat,
        style: Mark.Style,
        magnifying image: CGImage?,
        imageSize: CGSize,
        in context: CGContext
    ) {
        let lens = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.saveGState()
        context.addEllipse(in: lens)
        context.clip()
        if let image {
            context.saveGState()
            context.translateBy(x: center.x, y: center.y)
            context.scaleBy(x: style.zoom.rawValue, y: style.zoom.rawValue)
            context.translateBy(x: -center.x, y: -center.y)
            drawUpright(image, in: context, size: imageSize)
            context.restoreGState()
        }
        context.restoreGState()
        context.strokeEllipse(in: lens)
    }
}
