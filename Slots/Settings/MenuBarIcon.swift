import AppKit

/// The Menu bar icon: the Slots mark followed by the Current Slot's number, with an orange
/// dot while Screen Recording is missing.
///
/// The mark and number keep the menu bar's own tint while the dot keeps its colour, so the
/// image is drawn rather than left a template: AppKit tints a template image whole, dot
/// included. Every draw resolves that tint again, which is what lets the icon follow a
/// change of appearance.
enum MenuBarIcon {
    /// The mark's drawn size. The asset is the app icon's three pills, the lit one at full
    /// strength and the other two faded, so it reads as the app's logo in one colour.
    private static let markSize = NSSize(width: 12, height: 16)
    /// The space between the mark and the number.
    private static let gap: CGFloat = 2
    /// Monospaced digits keep every number the same width, so the icon never resizes as the
    /// Current Slot changes.
    private static var numberFont: NSFont { .monospacedDigitSystemFont(ofSize: 13, weight: .semibold) }
    /// The rect every image fills. The tray glyph shares it, so the status item keeps its
    /// width while the glyph stands in for the number.
    private static let size = NSSize(
        width: markSize.width + gap + ("0" as NSString).size(withAttributes: [.font: numberFont]).width.rounded(.up),
        height: 18
    )
    /// The tray glyph's drawn size, centred in the icon.
    private static let trayPointSize: CGFloat = 15
    /// The dot's diameter, and how far its corner sits from the icon's.
    private static let dotSize: CGFloat = 5
    private static let dotInset: CGFloat = 0.5

    /// The mark and the Current Slot's number.
    static func slot(_ number: Int, needsAttention: Bool) -> NSImage {
        image(description: "Slot \(number)", needsAttention: needsAttention) { rect in
            let mark = NSRect(
                x: rect.minX,
                y: rect.midY - markSize.height / 2,
                width: markSize.width,
                height: markSize.height
            )
            drawTinted(NSImage(resource: .menuBarMark), in: mark)
            drawNumber(number, in: NSRect(x: mark.maxX + gap, y: rect.minY, width: rect.maxX - mark.maxX - gap, height: rect.height))
        }
    }

    /// The tray glyph a filed Shot lands in. It carries the same dot as the number, so
    /// a Shot landing while the grant is missing doesn't hide it.
    static func tray(needsAttention: Bool) -> NSImage {
        image(description: "Filed", needsAttention: needsAttention) { rect in
            guard let glyph = NSImage(systemSymbolName: "tray.and.arrow.down", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: trayPointSize, weight: .regular))
            else { return }
            drawTinted(glyph, in: NSRect(
                x: rect.midX - glyph.size.width / 2,
                y: rect.midY - glyph.size.height / 2,
                width: glyph.size.width,
                height: glyph.size.height
            ))
        }
    }

    private static func image(
        description: String,
        needsAttention: Bool,
        content: @escaping (NSRect) -> Void
    ) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            content(rect)
            if needsAttention {
                drawDot(in: rect)
            }
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = needsAttention
            ? "\(description), Screen Recording is off"
            : description
        return image
    }

    /// A mask in the menu bar's tint: white in a dark menu bar, black in a light one. The
    /// mask is drawn and then filled with the tint the current appearance resolves to, so
    /// its shape and transparency stay and only its colour changes.
    private static func drawTinted(_ mask: NSImage, in target: NSRect) {
        mask.draw(in: target)
        NSColor.labelColor.set()
        target.fill(using: .sourceAtop)
    }

    /// The number in the menu bar's tint, its digit centred on the icon's middle.
    private static func drawNumber(_ number: Int, in rect: NSRect) {
        // `draw(at:)` takes the line's bottom-left; the baseline sits the descender above it.
        let baseline = rect.midY - numberFont.capHeight / 2
        ("\(number)" as NSString).draw(
            at: NSPoint(x: rect.minX, y: baseline + numberFont.descender),
            withAttributes: [.font: numberFont, .foregroundColor: NSColor.labelColor]
        )
    }

    /// The dot on the icon's top-right corner. `NSImage` draws from the bottom-left, so
    /// the top is the far end of the height.
    private static func drawDot(in rect: NSRect) {
        let dot = NSRect(
            x: rect.maxX - dotInset - dotSize,
            y: rect.maxY - dotInset - dotSize,
            width: dotSize,
            height: dotSize
        )
        NSColor.systemOrange.setFill()
        NSBezierPath(ovalIn: dot).fill()
    }
}
