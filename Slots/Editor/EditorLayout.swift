import AppKit
import CoreGraphics
import SlotsKit

/// One screen, as the editor needs it: the whole frame and the part the menu bar and the
/// Dock leave visible, both in AppKit's screen space.
struct EditorScreen: Equatable {
    let frame: CGRect
    let visible: CGRect

    init(frame: CGRect, visible: CGRect) {
        self.frame = frame
        self.visible = visible
    }

    init(_ screen: NSScreen) {
        self.init(frame: screen.frame, visible: screen.visibleFrame)
    }

    /// How far the visible area starts below the screen's top edge.
    var topInset: CGFloat { frame.maxY - visible.maxY }
}

/// Where the editor's parts sit, in the stage's coordinates: the screen's top-left corner is
/// (0, 0) and y grows down, the way the Preview's card measures itself.
struct EditorFrames: Equatable {
    var sheet: CGRect
    var shot: CGRect
    var comment: CGRect
    var controls: CGRect
    var tools: CGRect

    /// The parts that take the mouse. Everywhere else a click reaches the app underneath
    /// (spec 24, story 42).
    var hitRegions: [CGRect] { [sheet, tools] }

    /// Where the crop box draws and takes its drags while cropping: the image and the room the
    /// sheet keeps around it for the handles at its edge (spec 24, story 66).
    var cropOverlay: CGRect {
        shot.insetBy(dx: -EditorLayout.cropHandleRoom, dy: -EditorLayout.cropHandleRoom)
    }

    /// Whether a point in the stage's coordinates is over the editor.
    func takes(_ point: CGPoint) -> Bool {
        hitRegions.contains { $0.contains(point) }
    }
}

/// The editor's measurements (spec 24, Editor): one glass sheet holding the Shot, the
/// Comment, and the control row, with the tool column beside it.
///
/// The numbers the spec fixes are here as constants, and the sheet's size is worked out from
/// them and the Shot: nothing here measures a drawn view, so the sizing holds on every screen
/// and after every Comment.
enum EditorLayout {
    /// The sheet's corners, its padding, and the gap between its rows.
    static let cornerRadius: CGFloat = 24
    static let padding: CGFloat = 14
    static let spacing: CGFloat = 12

    /// How far the sheet sits below the top of the visible screen area.
    static let topInset: CGFloat = 24

    /// What a large Shot leaves free: 98 pt on each side, and 202 pt below.
    static let sideInset: CGFloat = 98
    static let bottomInset: CGFloat = 202

    /// The sheet's narrowest, and how far a small Shot grows: up to 3×, until it is 380 pt
    /// wide or 240 pt tall.
    static let minimumWidth: CGFloat = 380
    static let growth: CGFloat = 3
    static let growthLimit = CGSize(width: 380, height: 240)

    /// The Shot's corners inside the sheet: the ones it already has in the Preview's card.
    static let shotCornerRadius: CGFloat = 10

    /// The room a crop's box keeps around the image, so the brackets on its corners and the edges
    /// between them sit on the image rather than against the sheet (spec 24, story 66).
    static let cropHandleRoom: CGFloat = 22

    /// The control row's height.
    static let controlRowHeight: CGFloat = 28

    /// The Comment starts at two lines, grows to six, and scrolls after that.
    static let commentMinimumLines = 2
    static let commentMaximumLines = 6
    static let commentFontSize: CGFloat = 13
    /// The room the Comment's text view keeps above and below its first and last line.
    static let commentInset: CGFloat = 4

    /// The tool column: 46 pt wide, 14 pt left of the sheet, aligned with its top.
    static let toolColumnWidth: CGFloat = 46
    static let toolColumnGap: CGFloat = 14
    static let toolColumnCornerRadius: CGFloat = 14

    /// What the column keeps around its buttons, and the room one tool's button takes.
    static let toolColumnPadding: CGFloat = 8
    static let toolButtonSize: CGFloat = 30
    static let toolButtonSpacing: CGFloat = 2
    /// The room the divider above Crop keeps on each side.
    static let toolDividerSpacing: CGFloat = 4

    /// The tool column's height: Select, the eight drawing tools, the colour swatch, a divider,
    /// and Crop, in the column's own padding.
    static var toolColumnHeight: CGFloat {
        toolColumnPadding * 2
            + toolButtonSize * 11
            + toolButtonSpacing * 11
            + toolDividerSpacing * 2
            + 1
    }

    // MARK: - The sheet

    /// Where every part of the editor sits for a Shot of `shotPoints` with `comment` on
    /// `screen`, with the Shot shrunk to leave the crop's handles their room while `cropping`.
    ///
    /// The sheet sizes itself to the whole image while cropping, that room included, so the box's
    /// brackets and edges are on the glass rather than off its edge (spec 24, story 66).
    static func frames(
        shotPoints: CGSize,
        comment: String,
        on screen: EditorScreen,
        cropping: Bool = false
    ) -> EditorFrames {
        let image = shotSize(for: shotPoints, on: screen, cropping: cropping)
        // The room the sheet keeps around the image, on every side.
        let room = cropping ? cropHandleRoom : 0
        // The space the image and its room take inside the sheet.
        let drawn = CGSize(width: image.width + room * 2, height: image.height + room * 2)
        // The sheet is centred with the tool column beside it, so on a narrow screen it gives up
        // its minimum width rather than pushing the column off the edge.
        let width = min(
            max(minimumWidth, drawn.width + padding * 2),
            maximumSheetWidth(on: screen)
        )
        let commentHeight = self.commentHeight(text: comment, width: width - padding * 2)
        let height = padding + drawn.height + spacing + commentHeight + spacing + controlRowHeight + padding

        let sheet = CGRect(
            x: visibleOrigin(on: screen).x + ((screen.visible.width - width) / 2).rounded(),
            y: visibleOrigin(on: screen).y + topInset,
            width: width,
            height: height
        )
        let shotFrame = CGRect(
            x: sheet.minX + ((width - image.width) / 2).rounded(),
            y: sheet.minY + padding + room,
            width: image.width,
            height: image.height
        )
        let commentFrame = CGRect(
            x: sheet.minX + padding,
            y: shotFrame.maxY + spacing,
            width: width - padding * 2,
            height: commentHeight
        )
        let controlsFrame = CGRect(
            x: commentFrame.minX,
            y: commentFrame.maxY + spacing,
            width: commentFrame.width,
            height: controlRowHeight
        )
        let toolsFrame = CGRect(
            x: sheet.minX - toolColumnGap - toolColumnWidth,
            y: sheet.minY,
            width: toolColumnWidth,
            height: toolColumnHeight
        )
        return EditorFrames(
            sheet: sheet,
            shot: shotFrame,
            comment: commentFrame,
            controls: controlsFrame,
            tools: toolsFrame
        )
    }

    /// Where the visible area starts in the stage's coordinates.
    static func visibleOrigin(on screen: EditorScreen) -> CGPoint {
        CGPoint(x: screen.visible.minX - screen.frame.minX, y: screen.topInset)
    }

    /// The visible area the editor fits inside: 98 pt on each side, and 202 pt below.
    private static func room(on screen: EditorScreen) -> CGSize {
        CGSize(
            width: max(1, screen.visible.width - sideInset * 2),
            height: max(1, screen.visible.height - bottomInset)
        )
    }

    /// The widest the sheet can be with the tool column still on the screen: the sheet is
    /// centred, and the column sits one gap and its own width to its left.
    private static func maximumSheetWidth(on screen: EditorScreen) -> CGFloat {
        max(1, screen.visible.width - (toolColumnGap + toolColumnWidth) * 2)
    }

    /// The Shot's size in the editor, in points: large Shots shrink to fit the visible area
    /// minus 98 pt on each side and 202 pt below, and small ones grow up to 3× until they are
    /// 380 pt wide or 240 pt tall, whichever comes first, and never past that same room.
    ///
    /// While `cropping` the room loses `cropHandleRoom` on every side, which is what shrinks the
    /// image to leave its handles somewhere to sit (spec 24, story 66).
    static func shotSize(
        for points: CGSize,
        on screen: EditorScreen,
        cropping: Bool = false
    ) -> CGSize {
        guard points.width > 0, points.height > 0 else { return .zero }
        var room = Self.room(on: screen)
        if cropping {
            room = CGSize(
                width: max(1, room.width - cropHandleRoom * 2),
                height: max(1, room.height - cropHandleRoom * 2)
            )
        }
        let isSmall = points.width <= growthLimit.width && points.height <= growthLimit.height
        let factor = isSmall
            ? min(
                growth,
                growthLimit.width / points.width,
                growthLimit.height / points.height,
                room.width / points.width,
                room.height / points.height
            )
            : min(1, room.width / points.width, room.height / points.height)
        // A Shot that is not empty keeps 1 pt in each direction, so a thin strip stays drawn.
        return CGSize(
            width: max(1, (points.width * factor).rounded()),
            height: max(1, (points.height * factor).rounded())
        )
    }

    // MARK: - The Comment

    /// How many lines the Comment takes at `width`, which is what its height is computed from
    /// rather than measured after layout (spec 24, Editor).
    static func commentLines(text: String, width: CGFloat) -> Int {
        guard width > 0 else { return commentMinimumLines }
        let height = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: commentFont]
        ).height
        // A Comment ending in a line break keeps the line it opened for the caret, which the
        // measurement alone does not always count: "a\nb\n" is three lines, not two.
        return max(1, max(lineBreaks(in: text) + 1, Int((height / commentLineHeight).rounded())))
    }

    /// How many line breaks `text` holds, so a trailing one counts as the line it opens.
    private static func lineBreaks(in text: String) -> Int {
        text.reduce(into: 0) { count, character in
            if character.isNewline { count += 1 }
        }
    }

    /// The Comment's height: two lines at its shortest, six at its tallest, then it scrolls.
    static func commentHeight(text: String, width: CGFloat) -> CGFloat {
        let lines = min(
            max(commentLines(text: text, width: width), commentMinimumLines),
            commentMaximumLines
        )
        return CGFloat(lines) * commentLineHeight + commentInset
    }

    /// The height of one line of the Comment's font.
    static var commentLineHeight: CGFloat {
        let font = commentFont
        return (font.ascender - font.descender + font.leading).rounded(.up)
    }

    private static var commentFont: NSFont {
        .systemFont(ofSize: commentFontSize)
    }

    // MARK: - The control row

    /// What the control row holds, which is what decides how wide it is and how it shortens.
    struct ControlRowItems: Equatable {
        /// The five Slots' chip labels: their name, or "Slot N" for one never renamed.
        var slotLabels: [String]
        /// The Current Slot, marked with a dot.
        var currentSlot: Int
        /// The Slot a new Shot's Done files into.
        var chosenSlot: Int
        /// A saved Shot's Slot, shown as "<Slot name> · autosaves" on the left.
        var savedSlotLabel: String?
        /// Whether the Shot is new: only a new Shot has Slot chips and Discard.
        var isNew: Bool
        /// Whether Re-capture is the last change, which puts the Undo chip in the row.
        var isRecaptured: Bool
    }

    /// How much of the control row's labels is shown. The row shortens in three steps when it
    /// doesn't fit (spec 24, Editor).
    enum ControlRowStyle: Equatable {
        /// Full labels: named chips, "<Slot name> · autosaves", Copy + Discard, Copy + Save,
        /// Discard, and Save.
        case full
        /// Numbers-only chips and the saved Slot's name without "autosaves".
        case compact
        /// Icons only.
        case icons
    }

    /// The first of the three steps that fits `width`, and icons when none does.
    static func controlRowStyle(fitting width: CGFloat, for items: ControlRowItems) -> ControlRowStyle {
        for style in [ControlRowStyle.full, .compact, .icons]
        where controlRowWidth(style, items: items) <= width {
            return style
        }
        return .icons
    }

    /// How wide the control row is at one of the three steps, its gaps included.
    static func controlRowWidth(_ style: ControlRowStyle, items: ControlRowItems) -> CGFloat {
        var widths: [CGFloat] = []
        if items.isNew {
            let labels = style == .full ? items.slotLabels : items.slotLabels.indices.map { "\($0 + 1)" }
            widths += labels.enumerated().map { index, label in
                chipWidth(label, isCurrent: index + 1 == items.currentSlot)
            }
        } else if let label = items.savedSlotLabel {
            widths.append(textWidth(style == .full ? "\(label) · autosaves" : label, font: controlFont))
        }
        // The right side, in the order the row keeps room for: the Undo chip, then a new Shot's
        // Copy + Discard, Copy + Save, Discard, and Save, or a saved Shot's Re-capture,
        // Copy + Save, and Save.
        var actions: [String] = []
        if items.isRecaptured {
            actions.append(style == .full ? "Undo Re-captured" : "Undo")
        }
        if items.isNew {
            actions += ["Copy + Discard", "Copy + Save", "Discard"]
        } else {
            actions += ["Re-capture", "Copy + Save"]
        }
        actions.append("Save")
        widths += actions.map { actionWidth($0, style: style) }
        return widths.reduce(0, +) + controlSpacing * CGFloat(max(0, widths.count - 1))
    }

    /// The gap between the control row's items.
    private static let controlSpacing: CGFloat = 8
    /// The room a chip or a labelled button keeps around its text.
    private static let itemPadding: CGFloat = 8
    /// The dot marking the Current Slot, and the room it takes before a chip's label.
    static let currentDotSize: CGFloat = 6
    private static var controlFont: NSFont {
        .systemFont(ofSize: 11, weight: .medium)
    }

    /// The width of one Slot chip.
    static func chipWidth(_ label: String, isCurrent: Bool) -> CGFloat {
        let dot = isCurrent ? currentDotSize + 4 : 0
        return ceil(textWidth(label, font: controlFont) + dot + itemPadding * 2)
    }

    /// The width of one control-row button: its symbol and label, or just its symbol.
    static func actionWidth(_ action: String, style: ControlRowStyle) -> CGFloat {
        guard style != .icons else { return actionIconWidth + itemPadding * 2 }
        return actionIconWidth + 4 + ceil(textWidth(action, font: controlFont)) + itemPadding * 2
    }

    /// The width of a control-row button's symbol, which is the square its image keeps.
    private static let actionIconWidth: CGFloat = 13

    /// The width `text` takes at `font`, rounded up.
    private static func textWidth(_ text: String, font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    // MARK: - The style bar

    /// The glass bar that floats above the selected mark with its inks, its weights, its fill or
    /// zoom, and Delete (spec 24, story 60).
    ///
    /// Its size is worked out from what it holds, the way the control row's is, so the sheet can
    /// keep it inside itself without measuring a drawn view.
    static let styleBarPadding: CGFloat = 8
    static let styleBarSpacing: CGFloat = 6
    static let styleBarInkSize: CGFloat = 16
    static let styleBarPillHeight: CGFloat = 22
    static let styleBarPillPadding: CGFloat = 8
    static let styleBarDeleteWidth: CGFloat = 26
    static let styleBarCornerRadius: CGFloat = 12
    /// How far the bar floats above the mark it styles, and how far it keeps from the sheet's
    /// edges.
    static let styleBarGap: CGFloat = 8
    static let styleBarInset: CGFloat = 8

    /// The bar's height: the inks over the weights, the option, and Delete.
    static var styleBarHeight: CGFloat {
        styleBarPadding * 2 + styleBarInkSize + styleBarSpacing + styleBarPillHeight
    }

    /// The bar's size for a tool: eight inks in one row, and the weights, the tool's fill or
    /// zoom, and Delete in the next.
    static func styleBarSize(for tool: MarkupTool) -> CGSize {
        let inks = styleBarInkSize * CGFloat(Ink.allCases.count)
            + styleBarSpacing * CGFloat(Ink.allCases.count - 1)
        var controls = Weight.allCases.map { pillWidth($0.rawValue.capitalized) }
        switch tool {
        case .rectangle, .ellipse, .text:
            controls.append(pillWidth("Fill"))
        case .loupe:
            controls += Zoom.allCases.map { pillWidth($0.label) }
        case .select, .line, .arrow, .pen, .highlighter, .crop:
            break
        }
        controls.append(styleBarDeleteWidth)
        let second = controls.reduce(0, +) + styleBarSpacing * CGFloat(controls.count - 1)
        return CGSize(width: max(inks, second) + styleBarPadding * 2, height: styleBarHeight)
    }

    /// The width of one pill: its label, and the room it keeps around it. The pill draws itself at
    /// this width, so the bar's own width and its contents agree.
    static func pillWidth(_ label: String) -> CGFloat {
        ceil(textWidth(label, font: controlFont)) + styleBarPillPadding * 2
    }

    /// Where the bar sits for a mark whose bounds are `mark` in the stage's coordinates: above it,
    /// and inside the sheet at the edges. A mark at the top of the Shot puts the bar under it
    /// instead, where there is room (spec 24, story 60).
    static func styleBarFrame(above mark: CGRect, size: CGSize, in sheet: CGRect) -> CGRect {
        let room = sheet.insetBy(dx: styleBarInset, dy: styleBarInset)
        let above = mark.minY - styleBarGap - size.height
        let below = above < room.minY ? mark.maxY + styleBarGap : above
        // A mark low in the Shot, or below it, keeps the bar in the sheet's room.
        let y = min(max(below, room.minY), room.maxY - size.height)
        let x = min(max(mark.midX - size.width / 2, room.minX), room.maxX - size.width)
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
}
