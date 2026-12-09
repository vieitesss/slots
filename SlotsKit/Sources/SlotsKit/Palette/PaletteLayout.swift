import CoreGraphics

/// One screen as the palette needs it: the whole frame and the part the menu bar and the
/// Dock leave visible, both in AppKit's screen space.
///
/// It is the palette's own copy of the editor's `EditorScreen`, so this file stays free of
/// AppKit and its rules can be checked on their own.
public struct PaletteScreen: Equatable, Sendable {
    public let frame: CGRect
    public let visible: CGRect

    public init(frame: CGRect, visible: CGRect) {
        self.frame = frame
        self.visible = visible
    }

    /// How far the visible area starts below the screen's top edge.
    public var topInset: CGFloat { frame.maxY - visible.maxY }
}

/// The palette's measurements (spec 24, Palette): a compact glass panel with the Slot chips
/// across the top, the Shots' stack on the left, the large view and its Comment on the right,
/// and the footer the later palette items fill.
///
/// Every number is a constant and nothing measures a drawn view, so the panel sits the same on
/// every screen and reads the same in the tests. Positions are the panel's own coordinates: its
/// top-left corner is (0, 0) and y grows down, the way the Preview's card and the editor
/// measure themselves.
public enum PaletteLayout {
    /// The panel's size, and the corners and padding of its glass.
    ///
    /// The Height is the panel with no Hotkey-conflict banner; `size(showingBanner:)` adds the
    /// banner's row above the chips (spec 24, story 105).
    public static var size: CGSize { size(showingBanner: false) }
    public static let cornerRadius: CGFloat = 20
    public static let padding: CGFloat = 16
    public static let spacing: CGFloat = 12

    /// The one-line Hotkey-conflict banner above the chips, and its room.
    public static let bannerHeight: CGFloat = 24

    /// The chips row: one chip per Slot, side by side, with the gap between them.
    public static let chipsHeight: CGFloat = 26
    public static let chipSpacing: CGFloat = 8

    /// The band the stack and the large view share.
    public static let bodyHeight: CGFloat = 400

    /// The footer's room: the Copy and Edit buttons and the key hints.
    public static let footerHeight: CGFloat = 36

    /// The stack's column on the left, and the large view's on the right.
    public static let stackWidth: CGFloat = 196
    public static let largeWidth: CGFloat = 428
    public static let columnGap: CGFloat = 16

    /// The selected Shot's card in the stack: the size every card is scaled down from.
    public static let cardSize = CGSize(width: 172, height: 112)
    public static let cardCornerRadius: CGFloat = 8

    /// The large view's image area, and the Comment under it.
    public static let largeImageHeight: CGFloat = 292
    public static let commentHeight: CGFloat = 84
    public static let commentFontSize: CGFloat = 13

    /// The panel's size, given whether the Hotkey-conflict banner shows: the banner's row and the
    /// gap under it are the panel's own, so the parts below it keep their places.
    public static func size(showingBanner banner: Bool) -> CGSize {
        CGSize(
            width: 672,
            height: 518 + (banner ? bannerHeight + spacing : 0)
        )
    }

    /// Where everything below the top edge starts: under the banner's row when it shows.
    private static func topEdge(showingBanner banner: Bool) -> CGFloat {
        padding + (banner ? bannerHeight + spacing : 0)
    }

    /// The banner's row, above the chips, while another app holds a Hotkey.
    public static var bannerFrame: CGRect {
        CGRect(
            x: padding,
            y: padding,
            width: size.width - padding * 2,
            height: bannerHeight
        )
    }

    /// The chips, which take the panel's full width.
    public static func chipsFrame(showingBanner banner: Bool = false) -> CGRect {
        CGRect(
            x: padding,
            y: topEdge(showingBanner: banner),
            width: size.width - padding * 2,
            height: chipsHeight
        )
    }

    /// Where one Slot's chip sits, its number from 1.
    public static func chipFrame(_ slotNumber: Int, showingBanner banner: Bool = false) -> CGRect {
        let chips = chipsFrame(showingBanner: banner)
        let width = (chips.width - chipSpacing * CGFloat(Library.slotCount - 1))
            / CGFloat(Library.slotCount)
        let x = chips.minX + CGFloat(slotNumber - 1) * (width + chipSpacing)
        return CGRect(x: x, y: chips.minY, width: width, height: chipsHeight)
    }

    /// The band the stack and the large view share.
    public static func bodyFrame(showingBanner banner: Bool = false) -> CGRect {
        CGRect(
            x: padding,
            y: chipsFrame(showingBanner: banner).maxY + spacing,
            width: size.width - padding * 2,
            height: bodyHeight
        )
    }

    /// The stack's column, which is also the part of the screen that scrolls the selection.
    public static func stackFrame(showingBanner banner: Bool = false) -> CGRect {
        let body = bodyFrame(showingBanner: banner)
        return CGRect(x: body.minX, y: body.minY, width: stackWidth, height: bodyHeight)
    }

    /// Where the selected Shot's card is centred: the middle of the stack's column, which is
    /// where every other card is scaled down from.
    public static func stackCentre(showingBanner banner: Bool = false) -> CGPoint {
        let stack = stackFrame(showingBanner: banner)
        return CGPoint(x: stack.midX, y: stack.midY)
    }

    /// The large view's image area.
    public static func largeImageFrame(showingBanner banner: Bool = false) -> CGRect {
        CGRect(
            x: stackFrame(showingBanner: banner).maxX + columnGap,
            y: bodyFrame(showingBanner: banner).minY,
            width: largeWidth,
            height: largeImageHeight
        )
    }

    /// Where an image of `imageSize` draws when it is fitted whole inside `rect`: the large view's
    /// image, and the rect the editor's handover flies from (spec 24, story 93).
    public static func fitted(_ imageSize: CGSize, in rect: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return rect }
        let scale = min(rect.width / imageSize.width, rect.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(
            x: rect.midX - size.width / 2,
            y: rect.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    /// The Comment's area under the large view.
    public static func commentFrame(showingBanner banner: Bool = false) -> CGRect {
        let large = largeImageFrame(showingBanner: banner)
        return CGRect(
            x: large.minX,
            y: large.maxY + spacing,
            width: largeWidth,
            height: commentHeight
        )
    }

    /// The footer row: the Copy and Edit buttons, and the key hints.
    public static func footerFrame(showingBanner banner: Bool = false) -> CGRect {
        let body = bodyFrame(showingBanner: banner)
        return CGRect(
            x: body.minX,
            y: body.maxY + spacing,
            width: body.width,
            height: footerHeight
        )
    }

    /// Where the panel sits on a screen: centred on the part the menu bar and the Dock leave
    /// visible, in the stage's coordinates (the screen's top-left corner is (0, 0), y down).
    public static func panelFrame(on screen: PaletteScreen, showingBanner banner: Bool = false) -> CGRect {
        let size = size(showingBanner: banner)
        return CGRect(
            x: screen.visible.minX - screen.frame.minX
                + ((screen.visible.width - size.width) / 2).rounded(),
            y: screen.topInset + ((screen.visible.height - size.height) / 2).rounded(),
            width: size.width,
            height: size.height
        )
    }

    // MARK: - The toast and the confirmation

    /// The undo toast's width and height: the footer's row, between its buttons and its hints, so
    /// a delete never moves anything and the toast sits where the eye already is.
    public static let toastSize = CGSize(width: 208, height: 28)

    /// Where the toast sits: centred over the footer, which is the row it shares.
    public static func toastFrame(showingBanner banner: Bool = false) -> CGRect {
        let footer = footerFrame(showingBanner: banner)
        return CGRect(
            x: footer.midX - toastSize.width / 2,
            y: footer.midY - toastSize.height / 2,
            width: toastSize.width,
            height: toastSize.height
        )
    }

    /// The Clear Slot confirmation's card, centred over the panel, over everything it covers.
    public static let confirmationSize = CGSize(width: 320, height: 120)
    public static func confirmationFrame() -> CGRect {
        let panel = size
        return CGRect(
            x: (panel.width - confirmationSize.width) / 2,
            y: (panel.height - confirmationSize.height) / 2,
            width: confirmationSize.width,
            height: confirmationSize.height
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
    public static func clickCloses(at point: CGPoint, panel: CGRect, icon: CGRect?) -> Bool {
        guard !panel.contains(point) else { return false }
        return !(icon?.contains(point) ?? false)
    }

    /// Which screen a point in AppKit's screen space is on: the one that holds it, or the
    /// nearest one when it sits in a gap between displays.
    ///
    /// That is the palette's one screen rule: it opens where the pointer is, which is the
    /// screen under the pointer for the Hotkey and the clicked menu bar's for a click.
    public static func screenIndex(containing point: CGPoint, screens: [CGRect]) -> Int? {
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

    // MARK: - What a drag in the panel lands on

    /// The Slot whose chip holds `point`, or nil when no chip does (spec 24, story 97).
    public static func chip(at point: CGPoint, showingBanner banner: Bool = false) -> Int? {
        (1...Library.slotCount).first { chipFrame($0, showingBanner: banner).contains(point) }
    }

    /// What a drag landing at `point` in the panel's coordinates is dropped on (spec 24, stories
    /// 96–97): a Slot's chip, or the place in the stack the point means. Anywhere else in the
    /// panel is no target at all, and neither is the chip of the Slot the dragged Shot already
    /// lives in, which the drop would not change (spec 24, story 97).
    public static func dropSpot(
        at point: CGPoint,
        stack: PaletteStack,
        selected: Int,
        count: Int,
        draggedSlot: Int,
        showingBanner banner: Bool = false
    ) -> PaletteDropSpot? {
        if let slot = chip(at: point, showingBanner: banner) {
            return slot == draggedSlot ? nil : .chip(slot)
        }
        guard stackFrame(showingBanner: banner).contains(point) else { return nil }
        return .stack(stack.dropIndex(at: point, selected: selected, count: count))
    }
}

/// What a drag inside the panel lands on: a Slot's chip, or a place in the stack, as the index in
/// the Slot the dragged Shot takes (spec 24, stories 96–97).
///
/// The panel keeps no drag type of its own: a drag that started in the panel is a Shot it already
/// knows, so its own drops are decided without a custom pasteboard type (spec 24, Drag-out).
public enum PaletteDropSpot: Equatable, Sendable {
    case chip(Int)
    case stack(Int)
}

/// The flat narrowing stack the viewed Slot's Shots make: the selected Shot centred at full
/// size, and each step away 14 % smaller and showing only its outer half (spec 24, stories 87
/// and 88).
///
/// Every card is centred on the column's spine, so the stack narrows without tilting. The
/// geometry is resting geometry: hover moves what is drawn, never where a card is, which is
/// what keeps the pointer from flickering between a card and the one it came forward over.
public struct PaletteStack: Equatable, Sendable {
    /// How much smaller each step away is.
    public static let shrink: CGFloat = 0.86
    /// How many Shots are visible on each side of the selection.
    public static let reach = 3

    /// The selected card's size.
    public var card = PaletteLayout.cardSize
    /// Where the selected card is centred, in the panel's coordinates.
    public var centre = PaletteLayout.stackCentre()

    public init(card: CGSize = PaletteLayout.cardSize, centre: CGPoint = PaletteLayout.stackCentre()) {
        self.card = card
        self.centre = centre
    }

    /// The size of a card `distance` steps away, in either direction.
    public func size(at distance: Int) -> CGSize {
        let scale = pow(Self.shrink, CGFloat(abs(distance)))
        return CGSize(width: card.width * scale, height: card.height * scale)
    }

    /// Where a card `distance` steps away rests: negative above the selection, positive below.
    ///
    /// Each step clears half of the card before it, so a card shows only the half of itself that
    /// reaches past the one in front.
    public func frame(at distance: Int) -> CGRect {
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
    /// between it and the selection fall behind it (spec 24, Palette, pointer). A distance the
    /// stack has no card at is no hover: the pointer can outlive the Shot it was over, and one
    /// Shot is one card, so only the distances the Shots on each side fill are drawn.
    public func drawOrder(above: Int, below: Int, hovered: Int? = nil) -> [Int] {
        let front = hovered.flatMap { $0 >= -above && $0 <= below ? $0 : nil } ?? 0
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

    /// One card the stack draws: the Shot's place in the Slot, and how far it sits from the
    /// selection, negative above and positive below.
    public struct Card: Equatable, Sendable {
        public var index: Int
        public var distance: Int

        public init(index: Int, distance: Int) {
            self.index = index
            self.distance = distance
        }
    }

    /// The cards the stack draws at a selection, farthest first, as the Shot each one is and how
    /// far it sits from the selection: `count` Shots with `selected` chosen.
    ///
    /// Each Shot is a card once, and a card is its Shot rather than a place in the stack, so a
    /// card keeps its identity while the selection moves and can be animated to its new place
    /// (spec 24, Palette, the stack). Every card's `index` is a Shot of the Slot: `0..<count`.
    public func cards(selected: Int, count: Int, hovered: Int? = nil) -> [Card] {
        guard count > 0 else { return [] }
        return drawOrder(above: selected, below: count - selected - 1, hovered: hovered)
            .map { Card(index: selected + $0, distance: $0) }
    }

    /// The card a point in the panel's coordinates is over, as a distance from the selection,
    /// or nil when it is over none of them.
    ///
    /// The nearest card is asked first: a point inside a far card's frame but behind the one in
    /// front of it belongs to the one in front, which is what the stack looks like.
    public func distance(at point: CGPoint, above: Int, below: Int) -> Int? {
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

    /// The index in the Slot that a drop at `point` in the panel's coordinates means: the card
    /// the point is over, or where between and past the cards it sits, in card steps from the
    /// selection. The result stays inside the Slot, so a drag to the bottom of the column reaches
    /// the last Shot even though the stack draws only three each side (spec 24, story 96).
    public func dropIndex(at point: CGPoint, selected: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let step = frame(at: 1).midY - frame(at: 0).midY
        guard step > 0 else { return selected }
        let distance = Int(((point.y - centre.y) / step).rounded())
        let bounded = min(max(distance, -selected), max(count - 1 - selected, 0))
        return min(max(selected + bounded, 0), count - 1)
    }
}

/// The stack as the panel draws it: the selected card centred where the Hotkey banner leaves the
/// stack's column, so the cards are drawn and hover-tested as one of the panel's rows (spec 24,
/// story 105).
extension PaletteStack {
    public init(showingBanner banner: Bool) {
        self.init(centre: PaletteLayout.stackCentre(showingBanner: banner))
    }
}

/// Scrolling over the stack moves the selection: one step per wheel notch, or per 24 pt of
/// trackpad travel (spec 24, story 89).
///
/// A trackpad reports far more events than notches, so its travel is carried between events and
/// the leftover stays for the next one; a change of direction drops it, so a hand that turns
/// around does not have to spend the old travel first.
public struct PaletteScrolling: Equatable, Sendable {
    /// How far a trackpad travels for one step.
    public static let pointsPerStep: CGFloat = 24

    /// The travel not yet spent on a step.
    private(set) var travelled: CGFloat = 0

    public init() {}

    /// How many Shots towards the end of the Slot one scroll moves the selection, where
    /// `deltaY` is the event's own: a positive one is a scroll towards the start.
    public mutating func selectionSteps(deltaY: CGFloat, precise: Bool) -> Int {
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
