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
        Group {
            if let captured = editor.image {
                Image(decorative: captured, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Rectangle().fill(Color.primary.opacity(0.08))
            }
        }
        .contentShape(Rectangle())
        // A click on the Shot gives the editor the keys back, the same as one on the glass.
        .onTapGesture { editor.takeKeys() }
    }

    /// The tool column, the Comment, and the control row: they fade in behind the opening
    /// flight and out again before the sheet leaves.
    private var panes: some View {
        ZStack {
            toolColumn
            commentField
            controlRow
        }
        .frame(width: screen.frame.width, height: screen.frame.height)
        .opacity(editor.panesOpacity)
        // Nothing in the sheet takes a click until it has landed.
        .allowsHitTesting(editor.phase == .editing)
    }

    /// The empty glass column the markup tools arrive in: 46 pt wide, 14 pt left of the sheet,
    /// aligned with its top.
    private var toolColumn: some View {
        Color.clear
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
