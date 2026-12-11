import AppKit
import CoreGraphics
import SlotsKit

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

    var topInset: CGFloat { frame.maxY - visible.maxY }
}

struct EditorFrames: Equatable {
    var sheet: CGRect
    var shot: CGRect
    var comment: CGRect
    var controls: CGRect
    var tools: CGRect

    var hitRegions: [CGRect] { [sheet, tools] }

    var cropOverlay: CGRect {
        shot.insetBy(dx: -EditorLayout.cropHandleRoom, dy: -EditorLayout.cropHandleRoom)
    }

    func takes(_ point: CGPoint) -> Bool {
        hitRegions.contains { $0.contains(point) }
    }
}

enum EditorLayout {
    static let cornerRadius: CGFloat = 24
    static let padding: CGFloat = 14
    static let spacing: CGFloat = 12

    static let topInset: CGFloat = 24

    static let sideInset: CGFloat = 98
    static let bottomInset: CGFloat = 202

    static let minimumWidth: CGFloat = 380
    static let growth: CGFloat = 3
    static let growthLimit = CGSize(width: 380, height: 240)

    static let shotCornerRadius: CGFloat = 10

    static let cropHandleRoom: CGFloat = 22

    static let controlRowHeight: CGFloat = 28

    static let commentMinimumLines = 2
    static let commentMaximumLines = 6
    static let commentFontSize: CGFloat = 13
    static let commentInset: CGFloat = 4

    static let toolColumnWidth: CGFloat = 46
    static let toolColumnGap: CGFloat = 14
    static let toolColumnCornerRadius: CGFloat = 14

    static let toolColumnPadding: CGFloat = 8
    static let toolButtonSize: CGFloat = 30
    static let toolButtonSpacing: CGFloat = 2
    static let toolDividerSpacing: CGFloat = 4

    static var toolColumnHeight: CGFloat {
        toolColumnPadding * 2
            + toolButtonSize * 11
            + toolButtonSpacing * 11
            + toolDividerSpacing * 2
            + 1
    }

    static func frames(
        shotPoints: CGSize,
        comment: String,
        on screen: EditorScreen,
        cropping: Bool = false
    ) -> EditorFrames {
        let image = shotSize(for: shotPoints, on: screen, cropping: cropping)
        let room = cropping ? cropHandleRoom : 0
        let drawn = CGSize(width: image.width + room * 2, height: image.height + room * 2)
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

    static func visibleOrigin(on screen: EditorScreen) -> CGPoint {
        CGPoint(x: screen.visible.minX - screen.frame.minX, y: screen.topInset)
    }

    private static func room(on screen: EditorScreen) -> CGSize {
        CGSize(
            width: max(1, screen.visible.width - sideInset * 2),
            height: max(1, screen.visible.height - bottomInset)
        )
    }

    private static func maximumSheetWidth(on screen: EditorScreen) -> CGFloat {
        max(1, screen.visible.width - (toolColumnGap + toolColumnWidth) * 2)
    }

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
        return CGSize(
            width: max(1, (points.width * factor).rounded()),
            height: max(1, (points.height * factor).rounded())
        )
    }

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

    private static func lineBreaks(in text: String) -> Int {
        text.reduce(into: 0) { count, character in
            if character.isNewline { count += 1 }
        }
    }

    static func commentHeight(text: String, width: CGFloat) -> CGFloat {
        let lines = min(
            max(commentLines(text: text, width: width), commentMinimumLines),
            commentMaximumLines
        )
        return CGFloat(lines) * commentLineHeight + commentInset
    }

    static var commentLineHeight: CGFloat {
        let font = commentFont
        return (font.ascender - font.descender + font.leading).rounded(.up)
    }

    private static var commentFont: NSFont {
        .systemFont(ofSize: commentFontSize)
    }

    struct ControlRowItems: Equatable {
        var slotLabels: [String]
        var currentSlot: Int
        var chosenSlot: Int
        var savedSlotLabel: String?
        var isNew: Bool
        var isRecaptured: Bool
    }

    enum ControlRowStyle: Equatable {
        case full
        case compact
        case icons
    }

    static func controlRowStyle(fitting width: CGFloat, for items: ControlRowItems) -> ControlRowStyle {
        for style in [ControlRowStyle.full, .compact, .icons]
        where controlRowWidth(style, items: items) <= width {
            return style
        }
        return .icons
    }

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

    private static let controlSpacing: CGFloat = 8
    private static let itemPadding: CGFloat = 8
    static let currentDotSize: CGFloat = 6
    private static var controlFont: NSFont {
        .systemFont(ofSize: 11, weight: .medium)
    }

    /// The width of a chip's label at the control row's font.
    static func labelWidth(_ label: String) -> CGFloat {
        ceil(textWidth(label, font: controlFont))
    }

    static func chipWidth(_ label: String, isCurrent: Bool) -> CGFloat {
        let dot = isCurrent ? currentDotSize + 4 : 0
        return labelWidth(label) + dot + itemPadding * 2
    }

    /// The chip's width while it shows its Slot's name: as much of the name as the row has room
    /// for, so a hovered chip never widens the row past its sheet nor shrinks another button.
    static func hoveredChipWidth(
        _ slot: Int,
        style: ControlRowStyle,
        items: ControlRowItems,
        fitting width: CGFloat
    ) -> CGFloat {
        let isCurrent = slot == items.currentSlot
        let name = items.slotLabels.indices.contains(slot - 1) ? items.slotLabels[slot - 1] : "\(slot)"
        return SlotChipLayout.hoveredWidth(
            nameWidth: chipWidth(name, isCurrent: isCurrent),
            numberWidth: chipWidth("\(slot)", isCurrent: isCurrent),
            rowWidth: width,
            rowFixedWidth: controlRowWidth(style, items: items)
        )
    }

    static func actionWidth(_ action: String, style: ControlRowStyle) -> CGFloat {
        guard style != .icons else { return actionIconWidth + itemPadding * 2 }
        return actionIconWidth + 4 + ceil(textWidth(action, font: controlFont)) + itemPadding * 2
    }

    private static let actionIconWidth: CGFloat = 13

    private static func textWidth(_ text: String, font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    static let styleBarPadding: CGFloat = 8
    static let styleBarSpacing: CGFloat = 6
    static let styleBarInkSize: CGFloat = 16
    static let styleBarPillHeight: CGFloat = 22
    static let styleBarPillPadding: CGFloat = 8
    static let styleBarDeleteWidth: CGFloat = 26
    static let styleBarCornerRadius: CGFloat = 12
    static let styleBarGap: CGFloat = 8
    static let styleBarInset: CGFloat = 8

    static var styleBarHeight: CGFloat {
        styleBarPadding * 2 + styleBarInkSize + styleBarSpacing + styleBarPillHeight
    }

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

    static func pillWidth(_ label: String) -> CGFloat {
        ceil(textWidth(label, font: controlFont)) + styleBarPillPadding * 2
    }

    static func styleBarFrame(above mark: CGRect, size: CGSize, in sheet: CGRect) -> CGRect {
        let room = sheet.insetBy(dx: styleBarInset, dy: styleBarInset)
        let above = mark.minY - styleBarGap - size.height
        let below = above < room.minY ? mark.maxY + styleBarGap : above
        let y = min(max(below, room.minY), room.maxY - size.height)
        let x = min(max(mark.midX - size.width / 2, room.minX), room.maxX - size.width)
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
}
