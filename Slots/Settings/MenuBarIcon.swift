import AppKit

/// The Menu bar icon: the Current Slot's number, with an orange dot while Screen
/// Recording is missing.
///
/// The number keeps the menu bar's own tint while the dot keeps its colour, so the
/// image is drawn rather than left a template: AppKit tints a template image whole,
/// dot included. Every draw resolves that tint again, which is what lets the icon
/// follow a change of appearance.
enum MenuBarIcon {
    /// The square the menu bar gives an icon.
    private static let size = NSSize(width: 18, height: 18)
    /// The number's drawn size, centred in the square.
    private static let glyphSize: CGFloat = 15
    /// The dot's diameter, and how far its corner sits from the icon's.
    private static let dotSize: CGFloat = 5
    private static let dotInset: CGFloat = 0.5

    /// The Current Slot, `1.square` through `5.square`.
    static func slot(_ number: Int, needsAttention: Bool) -> NSImage {
        image(
            symbol: "\(number).square",
            description: "Slot \(number)",
            needsAttention: needsAttention
        )
    }

    /// The tray glyph a filed Shot lands in. It carries the same dot as the number, so
    /// a Shot landing while the grant is missing doesn't hide it.
    static func tray(needsAttention: Bool) -> NSImage {
        image(symbol: "tray.and.arrow.down", description: "Filed", needsAttention: needsAttention)
    }

    private static func image(symbol: String, description: String, needsAttention: Bool) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            drawGlyph(symbol, in: rect)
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

    /// The number in the menu bar's tint: white in a dark menu bar, black in a light
    /// one. The symbol is a mask, so it is drawn and then filled with the tint the
    /// current appearance resolves to, instead of keeping the black it draws as.
    private static func drawGlyph(_ symbol: String, in rect: NSRect) {
        guard let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: glyphSize, weight: .regular))
        else { return }
        let target = NSRect(
            x: rect.midX - glyph.size.width / 2,
            y: rect.midY - glyph.size.height / 2,
            width: glyph.size.width,
            height: glyph.size.height
        )
        glyph.isTemplate = true
        glyph.draw(in: target)
        // Keeps the glyph's shape and replaces its colour, which is the tint.
        NSColor.labelColor.set()
        target.fill(using: .sourceAtop)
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
