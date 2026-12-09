import CoreGraphics
import SlotsKit

/// One screen as the palette needs it: the whole frame and the part the menu bar and the
/// Dock leave visible, both in AppKit's screen space.
///
/// It is the palette's own copy of the editor's `EditorScreen`, so this file stays free of
/// AppKit and its rules can be checked on their own.
struct PaletteScreen: Equatable {
    let frame: CGRect
    let visible: CGRect

    init(frame: CGRect, visible: CGRect) {
        self.frame = frame
        self.visible = visible
    }

    /// How far the visible area starts below the screen's top edge.
    var topInset: CGFloat { frame.maxY - visible.maxY }
}

/// The palette's measurements (spec 24, Palette): a compact glass panel with the Slot chips
/// across the top, the Shots' stack on the left, the large view and its Comment on the right,
/// and the footer the later palette items fill.
///
/// Every number is a constant and nothing measures a drawn view, so the panel sits the same on
/// every screen and reads the same in the tests. Positions are the panel's own coordinates: its
/// top-left corner is (0, 0) and y grows down, the way the Preview's card and the editor
/// measure themselves.
enum PaletteLayout {
    /// The panel's size, and the corners and padding of its glass.
    static let size = CGSize(width: 672, height: 518)
    static let cornerRadius: CGFloat = 20
    static let padding: CGFloat = 16
    static let spacing: CGFloat = 12

    /// The chips row: one chip per Slot, side by side, with the gap between them.
    static let chipsHeight: CGFloat = 26
    static let chipSpacing: CGFloat = 8

    /// The band the stack and the large view share.
    static let bodyHeight: CGFloat = 400

    /// The footer's room. The palette's actions arrive with app-palette-actions; until then the
    /// row is here so the panel does not change size when they land.
    static let footerHeight: CGFloat = 36

    /// The stack's column on the left, and the large view's on the right.
    static let stackWidth: CGFloat = 196
    static let largeWidth: CGFloat = 428
    static let columnGap: CGFloat = 16

    /// The selected Shot's card in the stack: the size every card is scaled down from.
    static let cardSize = CGSize(width: 172, height: 112)
    static let cardCornerRadius: CGFloat = 8

    /// The large view's image area, and the Comment under it.
    static let largeImageHeight: CGFloat = 292
    static let commentHeight: CGFloat = 84
    static let commentFontSize: CGFloat = 13

    /// The chips, which take the panel's full width.
    static var chipsFrame: CGRect {
        CGRect(x: padding, y: padding, width: size.width - padding * 2, height: chipsHeight)
    }

    /// Where one Slot's chip sits, its number from 1.
    static func chipFrame(_ slotNumber: Int) -> CGRect {
        let width = (chipsFrame.width - chipSpacing * CGFloat(Library.slotCount - 1))
            / CGFloat(Library.slotCount)
        let x = chipsFrame.minX + CGFloat(slotNumber - 1) * (width + chipSpacing)
        return CGRect(x: x, y: chipsFrame.minY, width: width, height: chipsHeight)
    }

    /// The band the stack and the large view share.
    static var bodyFrame: CGRect {
        CGRect(
            x: padding,
            y: chipsFrame.maxY + spacing,
            width: size.width - padding * 2,
            height: bodyHeight
        )
    }

    /// The stack's column, which is also the part of the screen that scrolls the selection.
    static var stackFrame: CGRect {
        CGRect(x: bodyFrame.minX, y: bodyFrame.minY, width: stackWidth, height: bodyHeight)
    }

    /// Where the selected Shot's card is centred: the middle of the stack's column, which is
    /// where every other card is scaled down from.
    static var stackCentre: CGPoint {
        CGPoint(x: stackFrame.midX, y: stackFrame.midY)
    }

    /// The large view's image area.
    static var largeImageFrame: CGRect {
        CGRect(
            x: stackFrame.maxX + columnGap,
            y: bodyFrame.minY,
            width: largeWidth,
            height: largeImageHeight
        )
    }

    /// The Comment's area under the large view.
    static var commentFrame: CGRect {
        CGRect(
            x: largeImageFrame.minX,
            y: largeImageFrame.maxY + spacing,
            width: largeWidth,
            height: commentHeight
        )
    }

    /// The footer row, which the palette's actions fill later.
    static var footerFrame: CGRect {
        CGRect(
            x: bodyFrame.minX,
            y: bodyFrame.maxY + spacing,
            width: bodyFrame.width,
            height: footerHeight
        )
    }

    /// Where the panel sits on a screen: centred on the part the menu bar and the Dock leave
    /// visible, in the stage's coordinates (the screen's top-left corner is (0, 0), y down).
    static func panelFrame(on screen: PaletteScreen) -> CGRect {
        CGRect(
            x: screen.visible.minX - screen.frame.minX
                + ((screen.visible.width - size.width) / 2).rounded(),
            y: screen.topInset + ((screen.visible.height - size.height) / 2).rounded(),
            width: size.width,
            height: size.height
        )
    }

    /// Whether a click closes the panel: one outside the glass does, except on the Menu bar icon,
    /// whose own click toggles the palette (spec 24, stories 81–83).
    ///
    /// That click reaches the palette on its way down, before the icon's action toggles on the
    /// way up, so closing here would make one click close and then re-open.
    ///
    /// Every rect and point is in the same space — AppKit's screen space, where the pointer is
    /// read.
    static func clickCloses(at point: CGPoint, panel: CGRect, icon: CGRect?) -> Bool {
        guard !panel.contains(point) else { return false }
        return !(icon?.contains(point) ?? false)
    }

    /// Which screen a point in AppKit's screen space is on: the one that holds it, or the
    /// nearest one when it sits in a gap between displays.
    ///
    /// That is the palette's one screen rule: it opens where the pointer is, which is the
    /// screen under the pointer for the Hotkey and the clicked menu bar's for a click.
    static func screenIndex(containing point: CGPoint, screens: [CGRect]) -> Int? {
        guard !screens.isEmpty else { return nil }
        var best: (index: Int, distance: CGFloat)?
        for (index, frame) in screens.enumerated() {
            // A point inside a display is no distance from it, so the first one wins.
            let dx = max(frame.minX - point.x, 0, point.x - frame.maxX)
            let dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
            let distance = dx * dx + dy * dy
            if let best, best.distance <= distance { continue }
            best = (index, distance)
        }
        return best?.index
    }
}

/// The flat narrowing stack the viewed Slot's Shots make: the selected Shot centred at full
/// size, and each step away 14 % smaller and showing only its outer half (spec 24, stories 87
/// and 88).
///
/// Every card is centred on the column's spine, so the stack narrows without tilting. The
/// geometry is resting geometry: hover moves what is drawn, never where a card is, which is
/// what keeps the pointer from flickering between a card and the one it came forward over.
struct PaletteStack: Equatable {
    /// How much smaller each step away is.
    static let shrink: CGFloat = 0.86
    /// How many Shots are visible on each side of the selection.
    static let reach = 3

    /// The selected card's size.
    var card = PaletteLayout.cardSize
    /// Where the selected card is centred, in the panel's coordinates.
    var centre = PaletteLayout.stackCentre

    /// The size of a card `distance` steps away, in either direction.
    func size(at distance: Int) -> CGSize {
        let scale = pow(Self.shrink, CGFloat(abs(distance)))
        return CGSize(width: card.width * scale, height: card.height * scale)
    }

    /// Where a card `distance` steps away rests: negative above the selection, positive below.
    ///
    /// Each step clears half of the card before it, so a card shows only the half of itself that
    /// reaches past the one in front.
    func frame(at distance: Int) -> CGRect {
        let scaled = size(at: distance)
        var offset: CGFloat = 0
        for step in 0..<abs(distance) {
            offset += size(at: step).height / 2
        }
        let y = distance < 0 ? centre.y - offset : centre.y + offset
        return CGRect(
            x: centre.x - scaled.width / 2,
            y: y - scaled.height / 2,
            width: scaled.width,
            height: scaled.height
        )
    }

    /// The distances the stack draws, farthest first, so each card covers the one behind it and
    /// the front one is on top. `above` and `below` are the Shots that exist on each side.
    ///
    /// `hovered` is the card the pointer brings forward: it is drawn last, at full size, and the
    /// rest are layered by their distance from it rather than from the selection, so the cards
    /// between it and the selection fall behind it (spec 24, Palette, pointer).
    func drawOrder(above: Int, below: Int, hovered: Int? = nil) -> [Int] {
        let front = hovered ?? 0
        let reach = min(Self.reach, max(above, below))
        var order: [Int] = []
        // Every card on the same ring around the front one is drawn in the same pass, from the
        // farthest ring inwards, so the ones nearer it cover the ones farther away.
        for step in stride(from: max(reach + front, reach - front), through: 1, by: -1) {
            let before = front - step
            let after = front + step
            if before >= -above, before >= -reach { order.append(before) }
            if after <= below, after <= reach { order.append(after) }
        }
        order.append(front)
        return order
    }

    /// The card a point in the panel's coordinates is over, as a distance from the selection,
    /// or nil when it is over none of them.
    ///
    /// The nearest card is asked first: a point inside a far card's frame but behind the one in
    /// front of it belongs to the one in front, which is what the stack looks like.
    func distance(at point: CGPoint, above: Int, below: Int) -> Int? {
        for step in 0...min(Self.reach, max(above, below)) {
            if step == 0 {
                if frame(at: 0).contains(point) { return 0 }
                continue
            }
            if step <= above, frame(at: -step).contains(point) { return -step }
            if step <= below, frame(at: step).contains(point) { return step }
        }
        return nil
    }
}

/// Scrolling over the stack moves the selection: one step per wheel notch, or per 24 pt of
/// trackpad travel (spec 24, story 89).
///
/// A trackpad reports far more events than notches, so its travel is carried between events and
/// the leftover stays for the next one; a change of direction drops it, so a hand that turns
/// around does not have to spend the old travel first.
struct PaletteScrolling: Equatable {
    /// How far a trackpad travels for one step.
    static let pointsPerStep: CGFloat = 24

    /// The travel not yet spent on a step.
    private(set) var travelled: CGFloat = 0

    /// How many Shots towards the end of the Slot one scroll moves the selection, where
    /// `deltaY` is the event's own: a positive one is a scroll towards the start.
    mutating func selectionSteps(deltaY: CGFloat, precise: Bool) -> Int {
        guard deltaY != 0 else { return 0 }
        guard precise else {
            // A wheel notch is one step, however coarse its distance is.
            return deltaY > 0 ? -1 : 1
        }
        if travelled != 0, (travelled < 0) != (deltaY < 0) { travelled = 0 }
        travelled += deltaY
        let steps = Int(travelled / Self.pointsPerStep)
        guard steps != 0 else { return 0 }
        travelled -= CGFloat(steps) * Self.pointsPerStep
        // The travel's sign runs the other way: a scroll back moves the selection on.
        return -steps
    }
}
