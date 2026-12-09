import AppKit
import SlotsKit
import SwiftUI

/// The editor's glass: the sheet that grew out of the Preview's card, with the Shot, the
/// Comment, and the control row inside it, and the tool column beside it (spec 24, Editor).
///
/// It draws on the stage of the screen the Shot came from, the same way the Preview's card
/// does, in the stage's coordinates: the screen's top-left corner is (0, 0) and y grows down.
struct EditorSheet: View {
    let editor: Editor
    let screen: NSScreen

    /// The card's corners and the Menu bar icon's, the two shapes the sheet shares with the
    /// surfaces it lands from and into.
    private static let iconCornerRadius: CGFloat = 7
    private static let iconSize = CGSize(width: 22, height: 22)
    /// How far a discarded sheet drops, and how much it shrinks on the way.
    private static let drop: CGFloat = 40
    private static let discardScale: CGFloat = 0.8

    private var frames: EditorFrames { editor.frames }

    var body: some View {
        ZStack {
            Color.clear
            glass
            shot
            cropOverlay
            panes
        }
        .frame(width: screen.frame.width, height: screen.frame.height)
    }

    // MARK: - Surfaces

    /// The sheet: it grows out of the card, and shrinks into the Menu bar icon when the Shot is
    /// filed. A click on it gives the editor the keys back.
    private var glass: some View {
        Morph(progress: editor.morph, flight: glassFlight) { radius in
            Color.clear
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .contentShape(Rectangle())
        }
        .opacity(editor.glassOpacity)
        .onTapGesture { editor.takeKeys() }
    }

    /// The Shot itself: one view from inside the card to its place in the sheet, and out to the
    /// Menu bar icon.
    private var shot: some View {
        Morph(progress: editor.morph, flight: shotFlight) { _ in
            image
        }
        .opacity(editor.shotOpacity)
    }

    private var image: some View {
        ZStack {
            if editor.image == nil {
                Rectangle().fill(Color.primary.opacity(0.08))
            }
            // The Shot and its Markup, drawn the way Copy draws them.
            MarkupCanvas(editor: editor)
            // The mark being typed in place: the canvas leaves it to this field, which draws the
            // letters and the caret where the mark's box is (spec 24, story 53).
            if let mark = editor.editingText {
                MarkupTextView(editor: editor, mark: mark)
            }
        }
    }

    /// The crop box over the whole image while the Crop tool has the sheet: it takes the drag, so
    /// the canvas under it keeps the marks on show, and it is out here rather than inside the Shot
    /// so that it takes the drag in the room around the image too, where the handles at the
    /// image's edge are grabbed (spec 24, stories 65-67).
    @ViewBuilder private var cropOverlay: some View {
        if editor.isCropping {
            CropOverlay(editor: editor)
                .frame(width: frames.cropOverlay.width, height: frames.cropOverlay.height)
                .position(x: frames.cropOverlay.midX, y: frames.cropOverlay.midY)
                .opacity(editor.shotOpacity)
        }
    }

    /// The tool column, the Comment, the control row, and the style bar: they fade in behind the
    /// opening flight and out again before the sheet leaves.
    private var panes: some View {
        ZStack {
            toolColumn
            commentField
            controlRow
            styleBar
        }
        .frame(width: screen.frame.width, height: screen.frame.height)
        .opacity(editor.panesOpacity)
        // Nothing in the sheet takes a click until it has landed.
        .allowsHitTesting(editor.phase == .editing)
    }

    /// The tool column: glass, with the tools, the colour swatch, and Crop inside it. It fades in
    /// with the Comment and the control row, and nothing in it takes a click on its own.
    private var toolColumn: some View {
        ToolColumn(editor: editor)
            .glassEffect(
                .regular,
                in: RoundedRectangle(
                    cornerRadius: EditorLayout.toolColumnCornerRadius,
                    style: .continuous
                )
            )
            .contentShape(Rectangle())
            .onTapGesture { editor.takeKeys() }
            .frame(width: frames.tools.width, height: frames.tools.height)
            .position(x: frames.tools.midX, y: frames.tools.midY)
    }

    private var commentField: some View {
        CommentField(editor: editor)
            .frame(width: frames.comment.width, height: frames.comment.height)
            .position(x: frames.comment.midX, y: frames.comment.midY)
    }

    private var controlRow: some View {
        ControlRow(editor: editor)
            .frame(width: frames.controls.width, height: frames.controls.height)
            .position(x: frames.controls.midX, y: frames.controls.midY)
    }

    /// The style bar above the selected mark: the inks, the weights, the fill or zoom, and Delete
    /// for the mark the sheet has selected (spec 24, story 60). The editor works out where it
    /// floats, so it stays inside the sheet at the edges.
    @ViewBuilder private var styleBar: some View {
        if let frame = editor.styleBarFrame {
            MarkupStyleBar(editor: editor)
                .position(x: frame.midX, y: frame.midY)
        }
    }

    // MARK: - Flights

    /// Where the glass is on its way: out of the Preview's card into the sheet, into the Menu
    /// bar icon, or away (spec 24, Motion).
    private var glassFlight: MorphFlight {
        switch editor.phase {
        case .opening, .editing:
            MorphFlight(
                from: editor.handover.card,
                to: frames.sheet,
                fromRadius: PreviewCard.cornerRadius,
                toRadius: EditorLayout.cornerRadius
            )
        case .filing:
            MorphFlight(
                from: frames.sheet,
                to: iconFrame,
                fromRadius: EditorLayout.cornerRadius,
                toRadius: Self.iconCornerRadius
            )
        case .discarding:
            MorphFlight(
                from: frames.sheet,
                to: Self.dropped(frames.sheet),
                fromRadius: EditorLayout.cornerRadius,
                toRadius: EditorLayout.cornerRadius * Self.discardScale
            )
        }
    }

    /// Where the Shot is on its way: the same flights, inside the glass.
    private var shotFlight: MorphFlight {
        switch editor.phase {
        case .opening, .editing:
            MorphFlight(
                from: editor.handover.shot,
                to: frames.shot,
                fromRadius: PreviewCard.shotCornerRadius,
                toRadius: EditorLayout.shotCornerRadius
            )
        case .filing:
            MorphFlight(
                from: frames.shot,
                to: iconFrame,
                fromRadius: EditorLayout.shotCornerRadius,
                toRadius: Self.iconCornerRadius
            )
        case .discarding:
            MorphFlight(
                from: frames.shot,
                to: Self.dropped(frames.shot),
                fromRadius: EditorLayout.shotCornerRadius,
                toRadius: EditorLayout.shotCornerRadius * Self.discardScale
            )
        }
    }

    /// Where a discarded Shot lands: the same shape, a fifth smaller and 40 pt lower.
    private static func dropped(_ rect: CGRect) -> CGRect {
        CGRect(
            x: rect.midX - rect.width * discardScale / 2,
            y: rect.midY - rect.height * discardScale / 2 + drop,
            width: rect.width * discardScale,
            height: rect.height * discardScale
        )
    }

    /// Where a filed Shot lands: the Menu bar icon, in this stage's coordinates.
    ///
    /// The icon is the app's status item. When it sits on another screen the Shot would fly off
    /// this one, so the icon's place in the menu bar is copied onto this screen and the Shot
    /// still lands in the corner beside the menu bar.
    private var iconFrame: CGRect {
        guard let icon = editor.iconFrame?() else {
            return CGRect(
                x: screen.frame.width - 16 - Self.iconSize.width,
                y: 0,
                width: Self.iconSize.width,
                height: Self.iconSize.height
            )
        }
        guard let iconScreen = NSScreen.screens.first(where: {
            $0.frame.contains(CGPoint(x: icon.midX, y: icon.midY))
        }), iconScreen.displayID != screen.displayID else {
            return local(icon)
        }
        return local(NSRect(
            x: screen.frame.maxX - (iconScreen.frame.maxX - icon.minX),
            y: screen.frame.maxY - (iconScreen.frame.maxY - icon.minY),
            width: icon.width,
            height: icon.height
        ))
    }

    /// A rect in AppKit's screen space, in this stage's coordinates.
    private func local(_ rect: NSRect) -> CGRect {
        CGRect(
            x: rect.minX - screen.frame.minX,
            y: screen.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }
}
